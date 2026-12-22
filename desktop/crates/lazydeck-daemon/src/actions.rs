use crate::config::ActionSpec;
use anyhow::{bail, Result};
use lazydeck_input::InputBackend;
use std::process::Stdio;
use tokio::process::Command;
use tracing::info;

pub async fn execute_action(
    action_id: &str,
    spec: &ActionSpec,
    input: &dyn InputBackend,
) -> Result<()> {
    match spec {
        ActionSpec::OpenUrl { url } => {
            info!(action_id, url = %url, "opening URL");
            open::that_detached(url)?;
            Ok(())
        }
        ActionSpec::Hotkey { keys } => {
            info!(action_id, ?keys, "sending hotkey");
            input.send_hotkey(keys)
        }
        ActionSpec::Media { command } => {
            info!(action_id, command = %command, "sending media command");
            input.send_media(command)
        }
        ActionSpec::Sequence { steps } => {
            for (index, step) in steps.iter().enumerate() {
                Box::pin(execute_action(&format!("{action_id}:{index}"), step, input)).await?;
            }
            Ok(())
        }
        ActionSpec::Shell {
            macos,
            windows,
            command,
        } => {
            let cmd_str = resolve_platform_shell(macos, windows, command)?;
            info!(action_id, "spawning predefined shell action");
            spawn_shell_detached(cmd_str)?;
            Ok(())
        }
    }
}

#[allow(unused_variables)]
fn resolve_platform_shell<'a>(
    macos: &'a Option<String>,
    windows: &'a Option<String>,
    fallback: &'a Option<String>,
) -> Result<&'a str> {
    #[cfg(target_os = "macos")]
    if let Some(s) = macos.as_deref().filter(|s| !s.trim().is_empty()) {
        return Ok(s);
    }
    #[cfg(target_os = "windows")]
    if let Some(s) = windows.as_deref().filter(|s| !s.trim().is_empty()) {
        return Ok(s);
    }
    if let Some(s) = fallback.as_deref().filter(|s| !s.trim().is_empty()) {
        return Ok(s);
    }
    bail!("no shell command configured for current OS")
}

fn spawn_shell_detached(cmd: &str) -> Result<()> {
    #[cfg(unix)]
    {
        let mut child = Command::new("sh")
            .arg("-c")
            .arg(cmd)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()?;
        tokio::spawn(async move {
            let _ = child.wait().await;
        });
    }
    #[cfg(windows)]
    {
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        let mut child = Command::new("cmd")
            .args(["/C", cmd])
            .creation_flags(CREATE_NO_WINDOW)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()?;
        tokio::spawn(async move {
            let _ = child.wait().await;
        });
    }
    Ok(())
}
