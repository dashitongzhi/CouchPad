use crate::audio::{AudioInputDevice, AudioInputState, AudioSwitchOutcome};
use crate::{InputBackend, PermissionStatus};
use anyhow::{bail, Result};
use lazydeck_protocol::{MouseButtonAction, MouseButtonKind};
use std::ffi::c_void;
use std::process::Command;
use std::sync::atomic::{AtomicBool, AtomicU16, Ordering};
use std::thread;
use std::time::Duration;

type CGEventRef = *mut c_void;
type CGEventSourceRef = *mut c_void;
type CGDirectDisplayID = u32;

#[repr(C)]
#[derive(Debug, Clone, Copy)]
struct CGPoint {
    x: f64,
    y: f64,
}

#[repr(C)]
#[derive(Debug, Clone, Copy)]
struct CGSize {
    width: f64,
    height: f64,
}

#[repr(C)]
#[derive(Debug, Clone, Copy)]
struct CGRect {
    origin: CGPoint,
    size: CGSize,
}

// CGEventType constants
const K_CG_EVENT_LEFT_MOUSE_DOWN: u32 = 1;
const K_CG_EVENT_LEFT_MOUSE_UP: u32 = 2;
const K_CG_EVENT_RIGHT_MOUSE_DOWN: u32 = 3;
const K_CG_EVENT_RIGHT_MOUSE_UP: u32 = 4;
const K_CG_EVENT_MOUSE_MOVED: u32 = 5;
const K_CG_EVENT_LEFT_MOUSE_DRAGGED: u32 = 6;
const K_CG_EVENT_RIGHT_MOUSE_DRAGGED: u32 = 7;
const K_CG_EVENT_FLAGS_CHANGED: u32 = 12;
const K_CG_EVENT_OTHER_MOUSE_DOWN: u32 = 25;
const K_CG_EVENT_OTHER_MOUSE_UP: u32 = 26;
const K_CG_EVENT_OTHER_MOUSE_DRAGGED: u32 = 27;

// CGMouseButton constants
const K_CG_MOUSE_BUTTON_LEFT: u32 = 0;
const K_CG_MOUSE_BUTTON_RIGHT: u32 = 1;
const K_CG_MOUSE_BUTTON_CENTER: u32 = 2;

// CGEventField constants
const K_CG_MOUSE_EVENT_CLICK_STATE: u32 = 1;
const K_CG_MOUSE_EVENT_DELTA_X: u32 = 4;
const K_CG_MOUSE_EVENT_DELTA_Y: u32 = 5;

// CGScrollEventUnit
const K_CG_SCROLL_EVENT_UNIT_PIXEL: u32 = 0;

// CGEventTapLocation
const K_CG_HID_EVENT_TAP: u32 = 0;

// CGEventFlags
const K_CG_EVENT_FLAG_MASK_SHIFT: u64 = 0x0002_0000;
const K_CG_EVENT_FLAG_MASK_CONTROL: u64 = 0x0004_0000;
const K_CG_EVENT_FLAG_MASK_ALTERNATE: u64 = 0x0008_0000;
const K_CG_EVENT_FLAG_MASK_COMMAND: u64 = 0x0010_0000;
const K_CG_EVENT_FLAG_MASK_NUMERIC_PAD: u64 = 0x0020_0000;
const K_CG_EVENT_FLAG_MASK_SECONDARY_FN: u64 = 0x0080_0000;
// Device-specific modifier masks (matching MicAirHotkey)
const NX_DEVICE_LCTL_KEY_MASK: u64 = 0x0000_0001;
const NX_DEVICE_LALT_KEY_MASK: u64 = 0x0000_0020;

#[link(name = "ApplicationServices", kind = "framework")]
extern "C" {
    fn AXIsProcessTrusted() -> bool;
}

#[link(name = "AppKit", kind = "framework")]
extern "C" {}

#[link(name = "objc")]
extern "C" {
    fn objc_getClass(name: *const libc::c_char) -> *mut c_void;
    fn sel_registerName(name: *const libc::c_char) -> *const c_void;
    fn objc_msgSend();
    fn objc_autoreleasePoolPush() -> *mut c_void;
    fn objc_autoreleasePoolPop(pool: *mut c_void);
}

#[link(name = "CoreGraphics", kind = "framework")]
extern "C" {
    fn CGEventCreate(source: CGEventSourceRef) -> CGEventRef;
    fn CGEventGetLocation(event: CGEventRef) -> CGPoint;
    fn CGEventCreateMouseEvent(
        source: CGEventSourceRef,
        mouse_type: u32,
        mouse_cursor_position: CGPoint,
        mouse_button: u32,
    ) -> CGEventRef;
    fn CGEventCreateScrollWheelEvent2(
        source: CGEventSourceRef,
        units: u32,
        wheel_count: u32,
        wheel1: i32,
        wheel2: i32,
        wheel3: i32,
    ) -> CGEventRef;
    fn CGEventCreateKeyboardEvent(
        source: CGEventSourceRef,
        virtual_key: u16,
        key_down: bool,
    ) -> CGEventRef;
    fn CGEventKeyboardSetUnicodeString(
        event: CGEventRef,
        string_length: usize,
        unicode_string: *const u16,
    );
    fn CGEventSetType(event: CGEventRef, event_type: u32);
    fn CGEventSetFlags(event: CGEventRef, flags: u64);
    fn CGEventSetIntegerValueField(event: CGEventRef, field: u32, value: i64);
    fn CGEventPost(tap: u32, event: CGEventRef);
    fn CGGetActiveDisplayList(
        max_displays: u32,
        active_displays: *mut CGDirectDisplayID,
        display_count: *mut u32,
    ) -> i32;
    fn CGDisplayBounds(display: CGDirectDisplayID) -> CGRect;
}

#[link(name = "CoreFoundation", kind = "framework")]
extern "C" {
    fn CFRelease(cf: *const c_void);
    fn CFStringGetCString(
        the_string: *const c_void,
        buffer: *mut libc::c_char,
        buffer_size: isize,
        encoding: u32,
    ) -> bool;
}

#[repr(C)]
struct AudioObjectPropertyAddress {
    m_selector: u32,
    m_scope: u32,
    m_element: u32,
}

#[link(name = "CoreAudio", kind = "framework")]
extern "C" {
    fn AudioObjectGetPropertyDataSize(
        in_object_id: u32,
        in_address: *const AudioObjectPropertyAddress,
        in_qualifier_data_size: u32,
        in_qualifier_data: *const c_void,
        out_data_size: *mut u32,
    ) -> i32;
    fn AudioObjectGetPropertyData(
        in_object_id: u32,
        in_address: *const AudioObjectPropertyAddress,
        in_qualifier_data_size: u32,
        in_qualifier_data: *const c_void,
        io_data_size: *mut u32,
        out_data: *mut c_void,
    ) -> i32;
    fn AudioObjectSetPropertyData(
        in_object_id: u32,
        in_address: *const AudioObjectPropertyAddress,
        in_qualifier_data_size: u32,
        in_qualifier_data: *const c_void,
        in_data_size: u32,
        in_data: *const c_void,
    ) -> i32;
}

const K_AUDIO_OBJECT_SYSTEM_OBJECT: u32 = 1;
const K_AUDIO_HARDWARE_PROP_DEVICES: u32 = 0x6465_7623; // 'dev#'
const K_AUDIO_HARDWARE_PROP_DEFAULT_INPUT: u32 = 0x6449_6E20; // 'dIn '
const K_AUDIO_OBJECT_PROP_NAME: u32 = 0x6C6E_616D; // 'lnam'
const K_AUDIO_DEVICE_PROP_STREAMS: u32 = 0x7374_6D23; // 'stm#'
const K_AUDIO_SCOPE_GLOBAL: u32 = 0x676C_6F62; // 'glob'
const K_AUDIO_SCOPE_INPUT: u32 = 0x696E_7074; // 'inpt'

fn enumerate_macos_audio_inputs() -> Vec<(u32, String)> {
    let mut results = Vec::new();
    unsafe {
        let addr = AudioObjectPropertyAddress {
            m_selector: K_AUDIO_HARDWARE_PROP_DEVICES,
            m_scope: K_AUDIO_SCOPE_GLOBAL,
            m_element: 0,
        };
        let mut size: u32 = 0;
        if AudioObjectGetPropertyDataSize(
            K_AUDIO_OBJECT_SYSTEM_OBJECT,
            &addr,
            0,
            std::ptr::null(),
            &mut size,
        ) != 0
            || size == 0
        {
            return results;
        }
        let count = (size as usize) / std::mem::size_of::<u32>();
        let mut device_ids = vec![0u32; count];
        if AudioObjectGetPropertyData(
            K_AUDIO_OBJECT_SYSTEM_OBJECT,
            &addr,
            0,
            std::ptr::null(),
            &mut size,
            device_ids.as_mut_ptr() as *mut c_void,
        ) != 0
        {
            return results;
        }

        for id in device_ids {
            let stream_addr = AudioObjectPropertyAddress {
                m_selector: K_AUDIO_DEVICE_PROP_STREAMS,
                m_scope: K_AUDIO_SCOPE_INPUT,
                m_element: 0,
            };
            let mut stream_size: u32 = 0;
            if AudioObjectGetPropertyDataSize(
                id,
                &stream_addr,
                0,
                std::ptr::null(),
                &mut stream_size,
            ) != 0
                || stream_size == 0
            {
                continue;
            }

            let name_addr = AudioObjectPropertyAddress {
                m_selector: K_AUDIO_OBJECT_PROP_NAME,
                m_scope: K_AUDIO_SCOPE_GLOBAL,
                m_element: 0,
            };
            let mut cf_name: *const c_void = std::ptr::null();
            let mut name_size = std::mem::size_of::<*const c_void>() as u32;
            if AudioObjectGetPropertyData(
                id,
                &name_addr,
                0,
                std::ptr::null(),
                &mut name_size,
                (&mut cf_name as *mut *const c_void) as *mut c_void,
            ) == 0
                && !cf_name.is_null()
            {
                let name = cf_string_to_rust(cf_name);
                CFRelease(cf_name);
                if !name.is_empty() {
                    results.push((id, name));
                }
            }
        }
    }
    results
}

fn current_macos_default_audio_input_id() -> Option<u32> {
    unsafe {
        let addr = AudioObjectPropertyAddress {
            m_selector: K_AUDIO_HARDWARE_PROP_DEFAULT_INPUT,
            m_scope: K_AUDIO_SCOPE_GLOBAL,
            m_element: 0,
        };
        let mut device_id: u32 = 0;
        let mut size = std::mem::size_of::<u32>() as u32;
        if AudioObjectGetPropertyData(
            K_AUDIO_OBJECT_SYSTEM_OBJECT,
            &addr,
            0,
            std::ptr::null(),
            &mut size,
            (&mut device_id as *mut u32) as *mut c_void,
        ) == 0
            && device_id != 0
        {
            Some(device_id)
        } else {
            None
        }
    }
}

fn list_macos_audio_input_devices() -> Vec<AudioInputDevice> {
    let default_id = current_macos_default_audio_input_id();
    enumerate_macos_audio_inputs()
        .into_iter()
        .map(|(id, name)| {
            let is_default = default_id == Some(id);
            AudioInputDevice {
                id: id.to_string(),
                name,
                is_default,
                is_default_communications: is_default,
                state: AudioInputState::Active,
            }
        })
        .collect()
}

fn set_macos_default_audio_input(target_name: &str) -> Result<()> {
    let trimmed = target_name.trim();
    if trimmed.is_empty() || trimmed.eq_ignore_ascii_case("system") {
        return Ok(());
    }
    let devices = enumerate_macos_audio_inputs();
    let Some((mut device_id, _)) = devices
        .into_iter()
        .find(|(id, n)| n == trimmed || id.to_string() == trimmed)
    else {
        bail!("audio input device not found: {}", trimmed);
    };
    unsafe {
        let addr = AudioObjectPropertyAddress {
            m_selector: K_AUDIO_HARDWARE_PROP_DEFAULT_INPUT,
            m_scope: K_AUDIO_SCOPE_GLOBAL,
            m_element: 0,
        };
        let status = AudioObjectSetPropertyData(
            K_AUDIO_OBJECT_SYSTEM_OBJECT,
            &addr,
            0,
            std::ptr::null(),
            std::mem::size_of::<u32>() as u32,
            (&mut device_id as *mut u32) as *const c_void,
        );
        if status != 0 {
            bail!("CoreAudio set default input failed (status={})", status);
        }
    }
    Ok(())
}

const K_CF_STRING_ENCODING_UTF8: u32 = 0x0800_0100;

fn cf_string_to_rust(cf_str: *const c_void) -> String {
    if cf_str.is_null() {
        return String::new();
    }
    let mut buf = [0i8; 512];
    unsafe {
        if CFStringGetCString(
            cf_str,
            buf.as_mut_ptr(),
            buf.len() as isize,
            K_CF_STRING_ENCODING_UTF8,
        ) {
            std::ffi::CStr::from_ptr(buf.as_ptr())
                .to_string_lossy()
                .into_owned()
        } else {
            String::new()
        }
    }
}

/// Read macOS System Settings -> Keyboard -> Dictation shortcut (AppleSymbolicHotKeys #164)
/// when enabled, returning (keycode, flags) if configured as a standard hotkey.
fn read_macos_dictation_hotkey() -> Option<(u16, u64)> {
    let out = Command::new("defaults")
        .args(["read", "com.apple.symbolichotkeys", "AppleSymbolicHotKeys"])
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&out.stdout);
    // Find standalone key `164 =` (preceded by start-of-string or whitespace, not `1164 =`)
    let mut search_from = 0;
    let key_idx = loop {
        let rel = text[search_from..].find("164 =")?;
        let abs = search_from + rel;
        let boundary_ok = abs == 0
            || text.as_bytes()[abs - 1].is_ascii_whitespace()
            || text.as_bytes()[abs - 1] == b'{';
        if boundary_ok {
            break abs;
        }
        search_from = abs + 5;
    };
    let open_rel = text[key_idx..].find('{')?;
    let mut depth = 0usize;
    let mut close_rel = None;
    for (offset, ch) in text[key_idx + open_rel..].char_indices() {
        match ch {
            '{' => depth += 1,
            '}' => {
                depth = depth.saturating_sub(1);
                if depth == 0 {
                    close_rel = Some(open_rel + offset + 1);
                    break;
                }
            }
            _ => {}
        }
    }
    let block = &text[key_idx..key_idx + close_rel?];
    if !block.contains("enabled = 1") {
        return None;
    }
    let p_idx = block.find("parameters =")?;
    let p_block = &block[p_idx..];
    let nums: Vec<u64> = p_block
        .split(|c: char| !c.is_ascii_digit())
        .filter(|s| !s.is_empty())
        .filter_map(|s| s.parse::<u64>().ok())
        .collect();
    if nums.len() >= 3 && nums[1] < 256 {
        return Some((nums[1] as u16, nums[2]));
    }
    None
}

const HELD_VOICE_NONE: u16 = 0xFFFE;
const HELD_VOICE_APPLE_DICTATION: u16 = 0xFFFF;
static HELD_VOICE_KEYCODE: AtomicU16 = AtomicU16::new(HELD_VOICE_NONE);
static HELD_VOICE_IS_MOD: AtomicBool = AtomicBool::new(false);

fn read_current_input_source_hint() -> String {
    // Reading HIToolbox preferences via `defaults` avoids calling Carbon TIS APIs off the main thread
    // (which triggers HIToolbox main-queue assertions on macOS 10.15+).
    let out = Command::new("defaults")
        .args(["read", "com.apple.HIToolbox", "AppleSelectedInputSources"])
        .output();
    match out {
        Ok(o) if o.status.success() => String::from_utf8_lossy(&o.stdout).to_ascii_lowercase(),
        _ => String::new(),
    }
}

fn resolve_voice_key_spec() -> (u16, u64, bool, bool) {
    let combined = read_current_input_source_hint();

    if combined.contains("wetype") {
        // 微信输入法 -> Left Control (keycode 59)
        (
            59,
            K_CG_EVENT_FLAG_MASK_CONTROL | NX_DEVICE_LCTL_KEY_MASK,
            true,
            false,
        )
    } else if combined.contains("chatterfly") {
        // Chatterfly -> Left Option (keycode 58)
        (
            58,
            K_CG_EVENT_FLAG_MASK_ALTERNATE | NX_DEVICE_LALT_KEY_MASK,
            true,
            false,
        )
    } else if combined.contains("doubao") {
        // 豆包输入法 -> Fn (keycode 63)
        (63, K_CG_EVENT_FLAG_MASK_SECONDARY_FN, true, false)
    } else if let Some((kc, flags)) = read_macos_dictation_hotkey() {
        // 遵循 macOS 系统设置 -> 键盘 -> 听写自定义快捷键 (#164)
        (kc, flags, false, false)
    } else {
        // Apple 原生拼音 / ABC / 其他输入法：使用双按 Fn 触发系统听写（不再发 F5 keycode 176，避免误唤 Siri）
        (63, K_CG_EVENT_FLAG_MASK_SECONDARY_FN, true, true)
    }
}

/// Detect active macOS input method via Carbon TIS and trigger its native voice-input hotkey,
/// automatically honoring macOS System Dictation shortcut (#164) and avoiding F5/Siri conflicts.
fn trigger_smart_voice_input() {
    let (kc, flags, is_mod, double_tap) = resolve_voice_key_spec();
    if is_mod {
        post_modifier_tap(kc, flags);
        if double_tap {
            thread::sleep(Duration::from_millis(85));
            post_modifier_tap(kc, flags);
        }
    } else {
        post_key_with_flags(kc, flags);
    }
}

fn trigger_voice_hold_down() {
    let (kc, flags, is_mod, double_tap) = resolve_voice_key_spec();
    if double_tap {
        // Apple native dictation has no hold-to-speak key; toggle cleanly with double-Fn instead of holding F5/Siri
        post_modifier_tap(kc, flags);
        thread::sleep(Duration::from_millis(85));
        post_modifier_tap(kc, flags);
        HELD_VOICE_KEYCODE.store(HELD_VOICE_APPLE_DICTATION, Ordering::Relaxed);
        HELD_VOICE_IS_MOD.store(true, Ordering::Relaxed);
        return;
    }
    HELD_VOICE_KEYCODE.store(kc, Ordering::Relaxed);
    HELD_VOICE_IS_MOD.store(is_mod, Ordering::Relaxed);
    unsafe {
        let down = CGEventCreateKeyboardEvent(std::ptr::null_mut(), kc, true);
        if !down.is_null() {
            if is_mod {
                CGEventSetType(down, K_CG_EVENT_FLAGS_CHANGED);
            }
            if flags != 0 {
                CGEventSetFlags(down, flags);
            }
            CGEventPost(K_CG_HID_EVENT_TAP, down);
            CFRelease(down);
        }
    }
}

fn trigger_voice_hold_up() {
    let kc = HELD_VOICE_KEYCODE.swap(HELD_VOICE_NONE, Ordering::Relaxed);
    let is_mod = HELD_VOICE_IS_MOD.swap(false, Ordering::Relaxed);
    if kc == HELD_VOICE_NONE {
        return;
    }
    if kc == HELD_VOICE_APPLE_DICTATION {
        // End Apple native dictation cleanly with Return/Done (single Fn tap ends dictation without invoking Siri)
        post_modifier_tap(63, K_CG_EVENT_FLAG_MASK_SECONDARY_FN);
        return;
    }
    unsafe {
        let up = CGEventCreateKeyboardEvent(std::ptr::null_mut(), kc, false);
        if !up.is_null() {
            if is_mod {
                CGEventSetType(up, K_CG_EVENT_FLAGS_CHANGED);
            }
            CGEventSetFlags(up, 0);
            CGEventPost(K_CG_HID_EVENT_TAP, up);
            CFRelease(up);
        }
    }
}

fn post_key_with_flags(keycode: u16, flags: u64) {
    unsafe {
        let down = CGEventCreateKeyboardEvent(std::ptr::null_mut(), keycode, true);
        if !down.is_null() {
            if flags != 0 {
                CGEventSetFlags(down, flags);
            }
            CGEventPost(K_CG_HID_EVENT_TAP, down);
            CFRelease(down);
        }
        thread::sleep(Duration::from_millis(24));
        let up = CGEventCreateKeyboardEvent(std::ptr::null_mut(), keycode, false);
        if !up.is_null() {
            CGEventSetFlags(up, 0);
            CGEventPost(K_CG_HID_EVENT_TAP, up);
            CFRelease(up);
        }
    }
}

fn post_modifier_tap(keycode: u16, down_flags: u64) {
    unsafe {
        let down = CGEventCreateKeyboardEvent(std::ptr::null_mut(), keycode, true);
        if !down.is_null() {
            CGEventSetType(down, K_CG_EVENT_FLAGS_CHANGED);
            CGEventSetFlags(down, down_flags);
            CGEventPost(K_CG_HID_EVENT_TAP, down);
            CFRelease(down);
        }
        thread::sleep(Duration::from_millis(35));
        let up = CGEventCreateKeyboardEvent(std::ptr::null_mut(), keycode, false);
        if !up.is_null() {
            CGEventSetType(up, K_CG_EVENT_FLAGS_CHANGED);
            CGEventSetFlags(up, 0);
            CGEventPost(K_CG_HID_EVENT_TAP, up);
            CFRelease(up);
        }
    }
}

// NX media key constants (<IOKit/hidsystem/ev_keymap.h>)
const NX_KEYTYPE_SOUND_UP: i32 = 0;
const NX_KEYTYPE_SOUND_DOWN: i32 = 1;
const NX_KEYTYPE_BRIGHTNESS_UP: i32 = 2;
const NX_KEYTYPE_BRIGHTNESS_DOWN: i32 = 3;
const NX_KEYTYPE_MUTE: i32 = 7;
const NX_KEYTYPE_PLAY: i32 = 16;
const NX_KEYTYPE_NEXT: i32 = 17;
const NX_KEYTYPE_PREVIOUS: i32 = 18;
const NS_EVENT_TYPE_SYSTEM_DEFINED: usize = 14;
const NX_SUBTYPE_AUX_CONTROL_BUTTONS: i16 = 8;

/// Create an autoreleased `CGEventRef` representing a native macOS hardware media key press/release.
/// Caller must run inside an autorelease pool and must NOT `CFRelease` the returned autoreleased `CGEventRef`.
unsafe fn create_nx_media_cg_event(key_type: i32, key_down: bool) -> CGEventRef {
    type MsgSendOtherEvent = unsafe extern "C" fn(
        *mut c_void,
        *const c_void,
        usize,
        CGPoint,
        usize,
        f64,
        isize,
        *const c_void,
        i16,
        isize,
        isize,
    ) -> *mut c_void;
    type MsgSendCGEvent = unsafe extern "C" fn(*mut c_void, *const c_void) -> CGEventRef;

    let cls = objc_getClass(c"NSEvent".as_ptr());
    if cls.is_null() {
        return std::ptr::null_mut();
    }
    let sel_other = sel_registerName(
        c"otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:"
            .as_ptr(),
    );
    let sel_cg = sel_registerName(c"CGEvent".as_ptr());

    let flags: usize = if key_down { 0x0a00 } else { 0x0b00 };
    let state_byte: isize = if key_down { 0x0a } else { 0x0b };
    let data1: isize = ((key_type as isize) << 16) | (state_byte << 8);

    let msg_other: MsgSendOtherEvent = std::mem::transmute(objc_msgSend as *const c_void);
    let ns_ev = msg_other(
        cls,
        sel_other,
        NS_EVENT_TYPE_SYSTEM_DEFINED,
        CGPoint { x: 0.0, y: 0.0 },
        flags,
        0.0,
        0,
        std::ptr::null(),
        NX_SUBTYPE_AUX_CONTROL_BUTTONS,
        data1,
        -1,
    );
    if ns_ev.is_null() {
        return std::ptr::null_mut();
    }
    let msg_cg: MsgSendCGEvent = std::mem::transmute(objc_msgSend as *const c_void);
    msg_cg(ns_ev, sel_cg)
}

fn post_nx_media_key(key_type: i32) {
    unsafe {
        let pool = objc_autoreleasePoolPush();
        let down = create_nx_media_cg_event(key_type, true);
        if !down.is_null() {
            CGEventPost(K_CG_HID_EVENT_TAP, down);
        }
        objc_autoreleasePoolPop(pool);
    }
    thread::sleep(Duration::from_millis(12));
    unsafe {
        let pool = objc_autoreleasePoolPush();
        let up = create_nx_media_cg_event(key_type, false);
        if !up.is_null() {
            CGEventPost(K_CG_HID_EVENT_TAP, up);
        }
        objc_autoreleasePoolPop(pool);
    }
}

fn spawn_reaped(mut cmd: Command) -> Result<()> {
    let mut child = cmd.spawn()?;
    thread::spawn(move || {
        let _ = child.wait();
    });
    Ok(())
}

/// Split UTF-8 text into UTF-16 chunks of at most 16 `u16` code units without splitting surrogate pairs.
/// `CGEventKeyboardSetUnicodeString` silently truncates payloads beyond ~20 UTF-16 units.
fn chunk_utf16_for_cgevent(text: &str) -> Vec<Vec<u16>> {
    const MAX_UNITS: usize = 16;
    let mut chunks = Vec::new();
    let mut cur = Vec::with_capacity(MAX_UNITS);
    let mut buf = [0u16; 2];
    for ch in text.chars() {
        let encoded = ch.encode_utf16(&mut buf);
        if !cur.is_empty() && cur.len() + encoded.len() > MAX_UNITS {
            chunks.push(std::mem::replace(&mut cur, Vec::with_capacity(MAX_UNITS)));
        }
        cur.extend_from_slice(encoded);
    }
    if !cur.is_empty() {
        chunks.push(cur);
    }
    chunks
}

fn post_unicode_chunk(utf16: &[u16]) {
    if utf16.is_empty() {
        return;
    }
    unsafe {
        let down = CGEventCreateKeyboardEvent(std::ptr::null_mut(), 0, true);
        if !down.is_null() {
            CGEventKeyboardSetUnicodeString(down, utf16.len(), utf16.as_ptr());
            CGEventPost(K_CG_HID_EVENT_TAP, down);
            CFRelease(down);
        }
        let up = CGEventCreateKeyboardEvent(std::ptr::null_mut(), 0, false);
        if !up.is_null() {
            CGEventKeyboardSetUnicodeString(up, utf16.len(), utf16.as_ptr());
            CGEventPost(K_CG_HID_EVENT_TAP, up);
            CFRelease(up);
        }
    }
}

pub struct MacInputBackend {
    left_down: AtomicBool,
    right_down: AtomicBool,
    middle_down: AtomicBool,
}

impl MacInputBackend {
    pub fn new() -> Self {
        Self {
            left_down: AtomicBool::new(false),
            right_down: AtomicBool::new(false),
            middle_down: AtomicBool::new(false),
        }
    }

    fn current_cursor_location() -> CGPoint {
        unsafe {
            let ev = CGEventCreate(std::ptr::null_mut());
            if ev.is_null() {
                return CGPoint { x: 0.0, y: 0.0 };
            }
            let pt = CGEventGetLocation(ev);
            CFRelease(ev);
            pt
        }
    }

    /// Clamp target point to the union bounding box of all active displays.
    fn clamp_to_displays(x: f64, y: f64) -> CGPoint {
        unsafe {
            let mut displays = [0u32; 16];
            let mut count: u32 = 0;
            if CGGetActiveDisplayList(16, displays.as_mut_ptr(), &mut count) != 0 || count == 0 {
                return CGPoint {
                    x: x.max(0.0),
                    y: y.max(0.0),
                };
            }
            let mut min_x = f64::INFINITY;
            let mut min_y = f64::INFINITY;
            let mut max_x = f64::NEG_INFINITY;
            let mut max_y = f64::NEG_INFINITY;
            for &id in &displays[..count as usize] {
                let b = CGDisplayBounds(id);
                min_x = min_x.min(b.origin.x);
                min_y = min_y.min(b.origin.y);
                max_x = max_x.max(b.origin.x + b.size.width - 1.0);
                max_y = max_y.max(b.origin.y + b.size.height - 1.0);
            }
            CGPoint {
                x: x.clamp(min_x, max_x),
                y: y.clamp(min_y, max_y),
            }
        }
    }

    fn post_mouse_event(
        event_type: u32,
        point: CGPoint,
        button: u32,
        delta: Option<(i64, i64)>,
        click_state: Option<i64>,
    ) {
        unsafe {
            let ev = CGEventCreateMouseEvent(std::ptr::null_mut(), event_type, point, button);
            if ev.is_null() {
                return;
            }
            if let Some((dx, dy)) = delta {
                CGEventSetIntegerValueField(ev, K_CG_MOUSE_EVENT_DELTA_X, dx);
                CGEventSetIntegerValueField(ev, K_CG_MOUSE_EVENT_DELTA_Y, dy);
            }
            if let Some(cs) = click_state {
                CGEventSetIntegerValueField(ev, K_CG_MOUSE_EVENT_CLICK_STATE, cs);
            }
            // Clear any stale modifier flags (e.g. Command/Control from prior hotkeys)
            // so clicking Dock icons never turns into Cmd+Click (Reveal in Finder) or Ctrl+Click.
            CGEventSetFlags(ev, 0);
            CGEventPost(K_CG_HID_EVENT_TAP, ev);
            CFRelease(ev);
        }
    }
}

impl InputBackend for MacInputBackend {
    fn check_permissions(&self) -> PermissionStatus {
        let trusted = unsafe { AXIsProcessTrusted() };
        if trusted {
            PermissionStatus {
                granted: true,
                guidance: None,
            }
        } else {
            PermissionStatus {
                granted: false,
                guidance: Some(
                    "macOS 尚未授予「辅助功能 (Accessibility)」权限，鼠标和快捷键注入将被系统拦截。\n\
                     请前往：系统设置 → 隐私与安全性 → 辅助功能，勾选当前终端（或 lazydeck-daemon）。\n\
                     快捷打开命令：open \"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility\""
                        .to_string(),
                ),
            }
        }
    }

    fn mouse_move(&self, dx: i16, dy: i16) -> Result<()> {
        if dx == 0 && dy == 0 {
            return Ok(());
        }
        let cur = Self::current_cursor_location();
        let next = Self::clamp_to_displays(cur.x + dx as f64, cur.y + dy as f64);

        let (event_type, button) = if self.left_down.load(Ordering::Relaxed) {
            (K_CG_EVENT_LEFT_MOUSE_DRAGGED, K_CG_MOUSE_BUTTON_LEFT)
        } else if self.right_down.load(Ordering::Relaxed) {
            (K_CG_EVENT_RIGHT_MOUSE_DRAGGED, K_CG_MOUSE_BUTTON_RIGHT)
        } else if self.middle_down.load(Ordering::Relaxed) {
            (K_CG_EVENT_OTHER_MOUSE_DRAGGED, K_CG_MOUSE_BUTTON_CENTER)
        } else {
            (K_CG_EVENT_MOUSE_MOVED, K_CG_MOUSE_BUTTON_LEFT)
        };

        Self::post_mouse_event(event_type, next, button, Some((dx as i64, dy as i64)), None);
        Ok(())
    }

    fn mouse_button(&self, button: MouseButtonKind, action: MouseButtonAction) -> Result<()> {
        let pos = Self::current_cursor_location();
        let (down_type, up_type, cg_btn, flag) = match button {
            MouseButtonKind::Left => (
                K_CG_EVENT_LEFT_MOUSE_DOWN,
                K_CG_EVENT_LEFT_MOUSE_UP,
                K_CG_MOUSE_BUTTON_LEFT,
                &self.left_down,
            ),
            MouseButtonKind::Right => (
                K_CG_EVENT_RIGHT_MOUSE_DOWN,
                K_CG_EVENT_RIGHT_MOUSE_UP,
                K_CG_MOUSE_BUTTON_RIGHT,
                &self.right_down,
            ),
            MouseButtonKind::Middle => (
                K_CG_EVENT_OTHER_MOUSE_DOWN,
                K_CG_EVENT_OTHER_MOUSE_UP,
                K_CG_MOUSE_BUTTON_CENTER,
                &self.middle_down,
            ),
        };

        match action {
            MouseButtonAction::Down => {
                flag.store(true, Ordering::Relaxed);
                Self::post_mouse_event(down_type, pos, cg_btn, None, Some(1));
            }
            MouseButtonAction::Up => {
                flag.store(false, Ordering::Relaxed);
                Self::post_mouse_event(up_type, pos, cg_btn, None, Some(1));
            }
            MouseButtonAction::Click => {
                Self::post_mouse_event(down_type, pos, cg_btn, None, Some(1));
                thread::sleep(Duration::from_millis(12));
                Self::post_mouse_event(up_type, pos, cg_btn, None, Some(1));
                flag.store(false, Ordering::Relaxed);
            }
            MouseButtonAction::DoubleClick => {
                Self::post_mouse_event(down_type, pos, cg_btn, None, Some(1));
                thread::sleep(Duration::from_millis(10));
                Self::post_mouse_event(up_type, pos, cg_btn, None, Some(1));
                thread::sleep(Duration::from_millis(30));
                Self::post_mouse_event(down_type, pos, cg_btn, None, Some(2));
                thread::sleep(Duration::from_millis(10));
                Self::post_mouse_event(up_type, pos, cg_btn, None, Some(2));
                flag.store(false, Ordering::Relaxed);
            }
        }
        Ok(())
    }

    fn mouse_scroll(&self, dx: i16, dy: i16) -> Result<()> {
        if dx == 0 && dy == 0 {
            return Ok(());
        }
        unsafe {
            let ev = CGEventCreateScrollWheelEvent2(
                std::ptr::null_mut(),
                K_CG_SCROLL_EVENT_UNIT_PIXEL,
                2,
                dy as i32,
                dx as i32,
                0,
            );
            if !ev.is_null() {
                CGEventPost(K_CG_HID_EVENT_TAP, ev);
                CFRelease(ev);
            }
        }
        Ok(())
    }

    fn send_hotkey(&self, keys: &[String]) -> Result<()> {
        if keys.is_empty() {
            bail!("empty hotkey list");
        }
        let mut flags: u64 = 0;
        let mut main_key: Option<u16> = None;

        for raw in keys {
            let k = raw.trim().to_ascii_lowercase();
            match k.as_str() {
                "cmd" | "command" | "meta" | "super" | "mod" => {
                    flags |= K_CG_EVENT_FLAG_MASK_COMMAND;
                }
                "ctrl" | "control" => {
                    flags |= K_CG_EVENT_FLAG_MASK_CONTROL;
                }
                "alt" | "option" | "opt" => {
                    flags |= K_CG_EVENT_FLAG_MASK_ALTERNATE;
                }
                "shift" => {
                    flags |= K_CG_EVENT_FLAG_MASK_SHIFT;
                }
                other => {
                    main_key = Some(
                        mac_virtual_keycode(other)
                            .ok_or_else(|| anyhow::anyhow!("unsupported macOS key: {}", other))?,
                    );
                }
            }
        }

        let keycode = main_key.ok_or_else(|| anyhow::anyhow!("hotkey missing non-modifier key"))?;
        // macOS WindowServer requires Fn + NumericPad flags on arrow keys for Mission Control / Spaces
        if matches!(keycode, 0x7b..=0x7e) {
            flags |= K_CG_EVENT_FLAG_MASK_NUMERIC_PAD | K_CG_EVENT_FLAG_MASK_SECONDARY_FN;
        }
        unsafe {
            let down = CGEventCreateKeyboardEvent(std::ptr::null_mut(), keycode, true);
            if !down.is_null() {
                CGEventSetFlags(down, flags);
                CGEventPost(K_CG_HID_EVENT_TAP, down);
                CFRelease(down);
            }
            thread::sleep(Duration::from_millis(12));
            let up = CGEventCreateKeyboardEvent(std::ptr::null_mut(), keycode, false);
            if !up.is_null() {
                CGEventSetFlags(up, flags);
                CGEventPost(K_CG_HID_EVENT_TAP, up);
                CFRelease(up);
            }
        }
        Ok(())
    }

    fn send_media(&self, command: &str) -> Result<()> {
        match command.trim().to_ascii_lowercase().as_str() {
            "volume_up" => post_nx_media_key(NX_KEYTYPE_SOUND_UP),
            "volume_down" => post_nx_media_key(NX_KEYTYPE_SOUND_DOWN),
            "mute" => post_nx_media_key(NX_KEYTYPE_MUTE),
            "play_pause" => post_nx_media_key(NX_KEYTYPE_PLAY),
            "next_track" | "next" => post_nx_media_key(NX_KEYTYPE_NEXT),
            "prev_track" | "previous" | "prev" => post_nx_media_key(NX_KEYTYPE_PREVIOUS),
            "brightness_up" => post_nx_media_key(NX_KEYTYPE_BRIGHTNESS_UP),
            "brightness_down" => post_nx_media_key(NX_KEYTYPE_BRIGHTNESS_DOWN),
            "input_source" => {
                self.send_hotkey(&["ctrl".into(), "space".into()])?;
            }
            "lock_screen" => {
                // Ctrl + Cmd + Q locks screen on macOS without requiring private frameworks
                self.send_hotkey(&["ctrl".into(), "cmd".into(), "q".into()])?;
            }
            "mission_control" => {
                let mut cmd = Command::new("open");
                cmd.args(["-a", "Mission Control"]);
                spawn_reaped(cmd)?;
            }
            "app_expose" => {
                let mut cmd = Command::new("open");
                cmd.args(["-a", "Mission Control", "--args", "2"]);
                spawn_reaped(cmd)?;
            }
            "show_desktop" => {
                let mut cmd = Command::new("open");
                cmd.args(["-a", "Mission Control", "--args", "1"]);
                spawn_reaped(cmd)?;
            }
            "voice_input" => {
                trigger_smart_voice_input();
            }
            "voice_hold_down" => {
                trigger_voice_hold_down();
            }
            "voice_hold_up" => {
                trigger_voice_hold_up();
            }
            other => bail!("unsupported media command: {}", other),
        }
        Ok(())
    }

    fn send_text(&self, text: &str) -> Result<()> {
        let chunks = chunk_utf16_for_cgevent(text);
        for (idx, chunk) in chunks.iter().enumerate() {
            if idx > 0 {
                thread::sleep(Duration::from_millis(4));
            }
            post_unicode_chunk(chunk);
        }
        Ok(())
    }

    fn list_audio_inputs(&self) -> Vec<String> {
        enumerate_macos_audio_inputs()
            .into_iter()
            .map(|(_, name)| name)
            .collect()
    }

    fn list_audio_input_devices(&self) -> Vec<AudioInputDevice> {
        list_macos_audio_input_devices()
    }

    fn set_audio_input(&self, device_name: &str) -> Result<()> {
        set_macos_default_audio_input(device_name)
    }

    fn set_audio_input_detailed(&self, device_name: &str) -> Result<AudioSwitchOutcome> {
        let trimmed = device_name.trim();
        if trimmed.is_empty() || trimmed.eq_ignore_ascii_case("system") {
            return Ok(AudioSwitchOutcome::KeptSystemDefault);
        }
        set_macos_default_audio_input(trimmed)?;
        let device = list_macos_audio_input_devices()
            .into_iter()
            .find(|d| d.name == trimmed || d.id == trimmed)
            .unwrap_or(AudioInputDevice {
                id: trimmed.to_string(),
                name: trimmed.to_string(),
                is_default: true,
                is_default_communications: true,
                state: AudioInputState::Active,
            });
        Ok(AudioSwitchOutcome::Switched { device })
    }
}

fn mac_virtual_keycode(key: &str) -> Option<u16> {
    Some(match key {
        "a" => 0x00,
        "s" => 0x01,
        "d" => 0x02,
        "f" => 0x03,
        "h" => 0x04,
        "g" => 0x05,
        "z" => 0x06,
        "x" => 0x07,
        "c" => 0x08,
        "v" => 0x09,
        "b" => 0x0b,
        "q" => 0x0c,
        "w" => 0x0d,
        "e" => 0x0e,
        "r" => 0x0f,
        "y" => 0x10,
        "t" => 0x11,
        "1" => 0x12,
        "2" => 0x13,
        "3" => 0x14,
        "4" => 0x15,
        "6" => 0x16,
        "5" => 0x17,
        "=" | "equal" => 0x18,
        "9" => 0x19,
        "7" => 0x1a,
        "-" | "minus" => 0x1b,
        "8" => 0x1c,
        "0" => 0x1d,
        "]" | "rightbracket" => 0x1e,
        "o" => 0x1f,
        "u" => 0x20,
        "[" | "leftbracket" => 0x21,
        "i" => 0x22,
        "p" => 0x23,
        "return" | "enter" => 0x24,
        "l" => 0x25,
        "j" => 0x26,
        "'" | "quote" => 0x27,
        "k" => 0x28,
        ";" | "semicolon" => 0x29,
        "\\" | "backslash" => 0x2a,
        "," | "comma" => 0x2b,
        "/" | "slash" => 0x2c,
        "n" => 0x2d,
        "m" => 0x2e,
        "." | "period" => 0x2f,
        "tab" => 0x30,
        "space" => 0x31,
        "`" | "grave" => 0x32,
        "backspace" | "delete" => 0x33,
        "esc" | "escape" => 0x35,
        "capslock" | "caps_lock" | "caps" => 0x39,
        "f1" => 0x7a,
        "f2" => 0x78,
        "f3" => 0x63,
        "f4" => 0x76,
        "f5" => 0x60,
        "f6" => 0x61,
        "f7" => 0x62,
        "f8" => 0x64,
        "f9" => 0x65,
        "f10" => 0x6d,
        "f11" => 0x67,
        "f12" => 0x6f,
        "prtsc" | "prtscr" | "printscreen" | "f13" => 0x69,
        "scrlk" | "scrolllock" | "f14" => 0x6b,
        "pause" | "f15" => 0x71,
        "ins" | "insert" | "help" => 0x72,
        "home" => 0x73,
        "pageup" | "pgup" => 0x74,
        "forwarddelete" | "fwd_delete" | "del" => 0x75,
        "end" => 0x77,
        "pagedown" | "pgdn" => 0x79,
        "left" => 0x7b,
        "right" => 0x7c,
        "down" => 0x7d,
        "up" => 0x7e,
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chunks_long_cjk_and_surrogate_pairs_without_truncation() {
        let input = "这是一段超过二十个字符的中文语音转写测试😀🚀，用来确认不会丢失任何字或表情！";
        let chunks = chunk_utf16_for_cgevent(input);
        assert!(chunks.len() >= 3);
        assert!(chunks.iter().all(|c| !c.is_empty() && c.len() <= 16));
        let reconstructed = String::from_utf16(&chunks.concat()).expect("valid UTF-16");
        assert_eq!(reconstructed, input);
    }

    #[test]
    fn builds_valid_nx_media_cgevent_without_posting() {
        unsafe {
            let pool = objc_autoreleasePoolPush();
            let down = create_nx_media_cg_event(NX_KEYTYPE_PLAY, true);
            let up = create_nx_media_cg_event(NX_KEYTYPE_PLAY, false);
            assert!(!down.is_null());
            assert!(!up.is_null());
            objc_autoreleasePoolPop(pool);
        }
    }
}
