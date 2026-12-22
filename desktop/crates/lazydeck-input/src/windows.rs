use crate::audio::{AudioInputDevice, AudioSwitchOutcome};
use crate::windows_audio::WindowsAudioController;
use crate::{InputBackend, PermissionStatus};
use anyhow::{bail, Result};
use lazydeck_protocol::{MouseButtonAction, MouseButtonKind};
use std::mem::size_of;
use std::thread;
use std::time::Duration;
use windows_sys::Win32::System::Shutdown::LockWorkStation;
use windows_sys::Win32::UI::HiDpi::{
    SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2,
};
use windows_sys::Win32::UI::Input::KeyboardAndMouse::{
    SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, INPUT_MOUSE, KEYBDINPUT, KEYEVENTF_EXTENDEDKEY,
    KEYEVENTF_KEYUP, KEYEVENTF_UNICODE, MOUSEEVENTF_HWHEEL, MOUSEEVENTF_LEFTDOWN,
    MOUSEEVENTF_LEFTUP, MOUSEEVENTF_MIDDLEDOWN, MOUSEEVENTF_MIDDLEUP, MOUSEEVENTF_MOVE,
    MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_RIGHTUP, MOUSEEVENTF_WHEEL, MOUSEINPUT, VK_BACK, VK_CAPITAL,
    VK_CONTROL, VK_DELETE, VK_DOWN, VK_END, VK_ESCAPE, VK_F1, VK_F10, VK_F11, VK_F12, VK_F2, VK_F3,
    VK_F4, VK_F5, VK_F6, VK_F7, VK_F8, VK_F9, VK_HOME, VK_INSERT, VK_LEFT, VK_LWIN,
    VK_MEDIA_NEXT_TRACK, VK_MEDIA_PLAY_PAUSE, VK_MEDIA_PREV_TRACK, VK_MENU, VK_NEXT, VK_OEM_1,
    VK_OEM_2, VK_OEM_3, VK_OEM_4, VK_OEM_5, VK_OEM_6, VK_OEM_7, VK_OEM_COMMA, VK_OEM_MINUS,
    VK_OEM_PERIOD, VK_OEM_PLUS, VK_PAUSE, VK_PRIOR, VK_RETURN, VK_RIGHT, VK_SCROLL, VK_SHIFT,
    VK_SNAPSHOT, VK_SPACE, VK_TAB, VK_UP, VK_VOLUME_DOWN, VK_VOLUME_MUTE, VK_VOLUME_UP,
};

pub struct WinInputBackend {
    audio: WindowsAudioController,
}

impl WinInputBackend {
    pub fn new() -> Self {
        unsafe {
            let _ = SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        }
        Self {
            audio: WindowsAudioController::new(),
        }
    }

    fn send_mouse(flags: u32, dx: i32, dy: i32, mouse_data: u32) {
        let input = INPUT {
            r#type: INPUT_MOUSE,
            Anonymous: INPUT_0 {
                mi: MOUSEINPUT {
                    dx,
                    dy,
                    mouseData: mouse_data,
                    dwFlags: flags,
                    time: 0,
                    dwExtraInfo: 0,
                },
            },
        };
        unsafe {
            SendInput(1, &input, size_of::<INPUT>() as i32);
        }
    }

    fn send_vk(vk: u16, key_up: bool) {
        let mut flags = if key_up { KEYEVENTF_KEYUP } else { 0 };
        if is_extended_vk(vk) {
            flags |= KEYEVENTF_EXTENDEDKEY;
        }
        let input = INPUT {
            r#type: INPUT_KEYBOARD,
            Anonymous: INPUT_0 {
                ki: KEYBDINPUT {
                    wVk: vk,
                    wScan: 0,
                    dwFlags: flags,
                    time: 0,
                    dwExtraInfo: 0,
                },
            },
        };
        unsafe {
            SendInput(1, &input, size_of::<INPUT>() as i32);
        }
    }
}

impl InputBackend for WinInputBackend {
    fn check_permissions(&self) -> PermissionStatus {
        PermissionStatus {
            granted: true,
            guidance: None,
        }
    }

    fn mouse_move(&self, dx: i16, dy: i16) -> Result<()> {
        if dx != 0 || dy != 0 {
            Self::send_mouse(MOUSEEVENTF_MOVE, dx as i32, dy as i32, 0);
        }
        Ok(())
    }

    fn mouse_button(&self, button: MouseButtonKind, action: MouseButtonAction) -> Result<()> {
        let (down_flag, up_flag) = match button {
            MouseButtonKind::Left => (MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP),
            MouseButtonKind::Right => (MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_RIGHTUP),
            MouseButtonKind::Middle => (MOUSEEVENTF_MIDDLEDOWN, MOUSEEVENTF_MIDDLEUP),
        };
        match action {
            MouseButtonAction::Down => Self::send_mouse(down_flag, 0, 0, 0),
            MouseButtonAction::Up => Self::send_mouse(up_flag, 0, 0, 0),
            MouseButtonAction::Click => {
                Self::send_mouse(down_flag, 0, 0, 0);
                thread::sleep(Duration::from_millis(10));
                Self::send_mouse(up_flag, 0, 0, 0);
            }
            MouseButtonAction::DoubleClick => {
                for _ in 0..2 {
                    Self::send_mouse(down_flag, 0, 0, 0);
                    thread::sleep(Duration::from_millis(10));
                    Self::send_mouse(up_flag, 0, 0, 0);
                    thread::sleep(Duration::from_millis(25));
                }
            }
        }
        Ok(())
    }

    fn mouse_scroll(&self, dx: i16, dy: i16) -> Result<()> {
        if dy != 0 {
            // Scale pixel delta to Win32 WHEEL_DELTA units
            let wheel = (dy as i32 * 4) as u32;
            Self::send_mouse(MOUSEEVENTF_WHEEL, 0, 0, wheel);
        }
        if dx != 0 {
            // Win32 MOUSEEVENTF_HWHEEL positive scrolls right, opposite to macOS CGEvent horizontal delta.
            let hwheel = (-(dx as i32) * 4) as u32;
            Self::send_mouse(MOUSEEVENTF_HWHEEL, 0, 0, hwheel);
        }
        Ok(())
    }

    fn send_hotkey(&self, keys: &[String]) -> Result<()> {
        if keys.is_empty() {
            bail!("empty hotkey list");
        }
        let mut vks = Vec::with_capacity(keys.len());
        for raw in keys {
            let k = raw.trim().to_ascii_lowercase();
            let vk = win_virtual_key(&k)
                .ok_or_else(|| anyhow::anyhow!("unsupported Windows key: {}", k))?;
            vks.push(vk);
        }
        for &vk in &vks {
            Self::send_vk(vk, false);
        }
        thread::sleep(Duration::from_millis(12));
        for &vk in vks.iter().rev() {
            Self::send_vk(vk, true);
        }
        Ok(())
    }

    fn send_media(&self, command: &str) -> Result<()> {
        match command.trim().to_ascii_lowercase().as_str() {
            "mission_control" => return self.send_hotkey(&["win".into(), "tab".into()]),
            "app_expose" => return self.send_hotkey(&["ctrl".into(), "alt".into(), "tab".into()]),
            "show_desktop" => return self.send_hotkey(&["win".into(), "d".into()]),
            "voice_input" => return self.send_hotkey(&["win".into(), "h".into()]),
            // Windows opens the input-method switcher with Win+Space. This is
            // the closest system-level equivalent to macOS's input-source key.
            "input_source" => return self.send_hotkey(&["win".into(), "space".into()]),
            // Windows voice typing is a toggle opened by Win+H. There is no
            // system-wide press-and-hold voice shortcut, so release is a no-op.
            "voice_hold_down" => return self.send_hotkey(&["win".into(), "h".into()]),
            "voice_hold_up" => return Ok(()),
            "volume_up" => {
                Self::send_vk(VK_VOLUME_UP, false);
                Self::send_vk(VK_VOLUME_UP, true);
            }
            "volume_down" => {
                Self::send_vk(VK_VOLUME_DOWN, false);
                Self::send_vk(VK_VOLUME_DOWN, true);
            }
            "mute" => {
                Self::send_vk(VK_VOLUME_MUTE, false);
                Self::send_vk(VK_VOLUME_MUTE, true);
            }
            "play_pause" => {
                Self::send_vk(VK_MEDIA_PLAY_PAUSE, false);
                Self::send_vk(VK_MEDIA_PLAY_PAUSE, true);
            }
            "next_track" | "next" => {
                Self::send_vk(VK_MEDIA_NEXT_TRACK, false);
                Self::send_vk(VK_MEDIA_NEXT_TRACK, true);
            }
            "prev_track" | "previous" | "prev" => {
                Self::send_vk(VK_MEDIA_PREV_TRACK, false);
                Self::send_vk(VK_MEDIA_PREV_TRACK, true);
            }
            "lock_screen" => unsafe {
                LockWorkStation();
            },
            other => bail!("unsupported media command: {}", other),
        }
        Ok(())
    }

    fn send_text(&self, text: &str) -> Result<()> {
        for unit in text.encode_utf16() {
            let down = INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 {
                    ki: KEYBDINPUT {
                        wVk: 0,
                        wScan: unit,
                        dwFlags: KEYEVENTF_UNICODE,
                        time: 0,
                        dwExtraInfo: 0,
                    },
                },
            };
            let up = INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 {
                    ki: KEYBDINPUT {
                        wVk: 0,
                        wScan: unit,
                        dwFlags: KEYEVENTF_UNICODE | KEYEVENTF_KEYUP,
                        time: 0,
                        dwExtraInfo: 0,
                    },
                },
            };
            unsafe {
                SendInput(2, [down, up].as_ptr(), size_of::<INPUT>() as i32);
            }
        }
        Ok(())
    }

    fn list_audio_inputs(&self) -> Vec<String> {
        self.audio.list_active_labels()
    }

    fn list_audio_input_devices(&self) -> Vec<AudioInputDevice> {
        self.audio.list_devices()
    }

    fn set_audio_input(&self, device_name: &str) -> Result<()> {
        self.audio.set_input(device_name).map(|_| ())?;
        Ok(())
    }

    fn set_audio_input_detailed(&self, device_name: &str) -> Result<AudioSwitchOutcome> {
        Ok(self.audio.set_input(device_name)?)
    }
}

fn win_virtual_key(key: &str) -> Option<u16> {
    if key.len() == 1 {
        let ch = key.as_bytes()[0];
        if ch.is_ascii_lowercase() {
            return Some((ch - b'a' + b'A') as u16);
        }
        if ch.is_ascii_digit() {
            return Some(ch as u16);
        }
    }
    Some(match key {
        "ctrl" | "control" | "mod" => VK_CONTROL,
        "cmd" | "command" | "meta" | "super" | "win" => VK_LWIN,
        "alt" | "option" | "opt" => VK_MENU,
        "shift" => VK_SHIFT,
        "tab" => VK_TAB,
        "capslock" | "caps_lock" | "caps" => VK_CAPITAL,
        "return" | "enter" => VK_RETURN,
        "space" => VK_SPACE,
        "esc" | "escape" => VK_ESCAPE,
        "backspace" | "delete" => VK_BACK,
        "forwarddelete" | "fwd_delete" | "del" => VK_DELETE,
        "ins" | "insert" | "help" => VK_INSERT,
        "home" => VK_HOME,
        "end" => VK_END,
        "pageup" | "pgup" => VK_PRIOR,
        "pagedown" | "pgdn" => VK_NEXT,
        "prtsc" | "prtscr" | "printscreen" => VK_SNAPSHOT,
        "scrlk" | "scrolllock" => VK_SCROLL,
        "pause" => VK_PAUSE,
        "left" => VK_LEFT,
        "right" => VK_RIGHT,
        "up" => VK_UP,
        "down" => VK_DOWN,
        "[" | "leftbracket" => VK_OEM_4,
        "]" | "rightbracket" => VK_OEM_6,
        ";" | "semicolon" => VK_OEM_1,
        "/" | "slash" => VK_OEM_2,
        "`" | "grave" => VK_OEM_3,
        "\\" | "backslash" => VK_OEM_5,
        "'" | "quote" => VK_OEM_7,
        "," | "comma" => VK_OEM_COMMA,
        "." | "period" => VK_OEM_PERIOD,
        "-" | "minus" => VK_OEM_MINUS,
        "=" | "equal" => VK_OEM_PLUS,
        "f1" => VK_F1,
        "f2" => VK_F2,
        "f3" => VK_F3,
        "f4" => VK_F4,
        "f5" => VK_F5,
        "f6" => VK_F6,
        "f7" => VK_F7,
        "f8" => VK_F8,
        "f9" => VK_F9,
        "f10" => VK_F10,
        "f11" => VK_F11,
        "f12" => VK_F12,
        _ => return None,
    })
}

fn is_extended_vk(vk: u16) -> bool {
    matches!(
        vk,
        VK_INSERT
            | VK_DELETE
            | VK_HOME
            | VK_END
            | VK_PRIOR
            | VK_NEXT
            | VK_LEFT
            | VK_RIGHT
            | VK_UP
            | VK_DOWN
            | VK_SNAPSHOT
            | VK_LWIN
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_remote_keys() {
        assert_eq!(win_virtual_key("capslock"), Some(VK_CAPITAL));
        assert_eq!(win_virtual_key("caps"), Some(VK_CAPITAL));
        assert_eq!(win_virtual_key("del"), Some(VK_DELETE));
        assert_eq!(win_virtual_key("ins"), Some(VK_INSERT));
        assert_eq!(win_virtual_key("home"), Some(VK_HOME));
        assert_eq!(win_virtual_key("end"), Some(VK_END));
        assert_eq!(win_virtual_key("pgup"), Some(VK_PRIOR));
        assert_eq!(win_virtual_key("pgdn"), Some(VK_NEXT));
        assert_eq!(win_virtual_key("prtscr"), Some(VK_SNAPSHOT));
        assert_eq!(win_virtual_key("scrlk"), Some(VK_SCROLL));
        assert_eq!(win_virtual_key("pause"), Some(VK_PAUSE));
        assert!(is_extended_vk(VK_DELETE));
        assert!(is_extended_vk(VK_HOME));
        assert!(is_extended_vk(VK_LEFT));
        assert!(!is_extended_vk(VK_SPACE));
        for key in ["win", "ctrl", "alt", "tab", "d", "h", "s", "left", "right"] {
            assert!(win_virtual_key(key).is_some(), "{key}");
        }
    }
}
