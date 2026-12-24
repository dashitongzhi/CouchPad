use anyhow::{Context, Result};
use lazydeck_protocol::{generate_token_hex, ActionItemDto, ConfigGroupDto, ConfigSyncPayload};
use notify::{Event, RecommendedWatcher, RecursiveMode, Watcher};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;
use tokio::sync::watch;
use tracing::{info, warn};

#[cfg(target_os = "windows")]
const DEFAULT_CONFIG_YAML: &str = include_str!("../../../config.windows.example.yaml");
#[cfg(not(target_os = "windows"))]
const DEFAULT_CONFIG_YAML: &str = include_str!("../../../config.example.yaml");

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct AppConfig {
    #[serde(default)]
    pub server: ServerConfig,
    #[serde(default)]
    pub auth: AuthConfig,
    #[serde(default)]
    pub touchpad: TouchpadConfig,
    #[serde(default)]
    pub groups: Vec<ActionGroup>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ServerConfig {
    #[serde(default)]
    pub name: String,
    #[serde(default = "default_lan_port")]
    pub lan_port: u16,
    #[serde(default = "default_usb_mobile_port")]
    pub usb_mobile_port: u16,
    #[serde(default = "default_true")]
    pub enable_mdns: bool,
    #[serde(default = "default_true")]
    pub enable_usbmux: bool,
}

impl Default for ServerConfig {
    fn default() -> Self {
        Self {
            name: String::new(),
            lan_port: default_lan_port(),
            usb_mobile_port: default_usb_mobile_port(),
            enable_mdns: true,
            enable_usbmux: true,
        }
    }
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct AuthConfig {
    #[serde(default)]
    pub token: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TouchpadConfig {
    #[serde(default = "default_sensitivity")]
    pub default_sensitivity: f32,
    #[serde(default = "default_true")]
    pub natural_scroll: bool,
}

impl Default for TouchpadConfig {
    fn default() -> Self {
        Self {
            default_sensitivity: default_sensitivity(),
            natural_scroll: true,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ActionGroup {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub items: Vec<ActionItem>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ActionItem {
    pub id: String,
    pub label: String,
    #[serde(default = "default_icon")]
    pub icon: String,
    #[serde(default = "default_accent")]
    pub accent: String,
    pub action: ActionSpec,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ActionSpec {
    OpenUrl {
        url: String,
    },
    Hotkey {
        keys: Vec<String>,
    },
    Shell {
        #[serde(default)]
        macos: Option<String>,
        #[serde(default)]
        windows: Option<String>,
        #[serde(default)]
        command: Option<String>,
    },
    Media {
        command: String,
    },
    Sequence {
        steps: Vec<ActionSpec>,
    },
}

fn default_lan_port() -> u16 {
    19420
}
fn default_usb_mobile_port() -> u16 {
    19421
}
fn default_true() -> bool {
    true
}
fn default_sensitivity() -> f32 {
    1.4
}
fn default_icon() -> String {
    "zap".to_string()
}
fn default_accent() -> String {
    "cyan".to_string()
}

pub struct ConfigSnapshot {
    pub version: u64,
    pub config: AppConfig,
    pub action_index: HashMap<String, ActionSpec>,
}

impl ConfigSnapshot {
    pub fn from_config(version: u64, config: AppConfig) -> Self {
        let mut action_index = HashMap::new();
        for g in &config.groups {
            for item in &g.items {
                action_index.insert(item.id.clone(), item.action.clone());
            }
        }
        Self {
            version,
            config,
            action_index,
        }
    }

    /// Build a sanitized payload for mobile UI rendering (never includes raw shell commands).
    pub fn to_sync_payload(
        &self,
        audio_inputs: Vec<String>,
        audio_input_devices: Vec<lazydeck_protocol::AudioInputDeviceDto>,
    ) -> ConfigSyncPayload {
        ConfigSyncPayload {
            version: self.version,
            default_sensitivity: self.config.touchpad.default_sensitivity,
            natural_scroll: self.config.touchpad.natural_scroll,
            audio_inputs,
            audio_input_devices,
            groups: self
                .config
                .groups
                .iter()
                .map(|g| ConfigGroupDto {
                    id: g.id.clone(),
                    name: g.name.clone(),
                    items: g
                        .items
                        .iter()
                        .map(|i| ActionItemDto {
                            id: i.id.clone(),
                            label: i.label.clone(),
                            icon: i.icon.clone(),
                            accent: i.accent.clone(),
                        })
                        .collect(),
                })
                .collect(),
        }
    }
}

/// Load config from `path`, creating it from the bundled example if missing,
/// and auto-generating a strong pre-shared token when `auth.token` is empty.
pub fn load_or_init_config(path: &Path) -> Result<AppConfig> {
    if !path.exists() {
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)?;
            }
        }
        std::fs::write(path, DEFAULT_CONFIG_YAML)
            .with_context(|| format!("failed to write default config to {}", path.display()))?;
        info!(path = %path.display(), "created default config.yaml");
    }

    let raw = std::fs::read_to_string(path)
        .with_context(|| format!("failed to read config at {}", path.display()))?;
    let mut cfg: AppConfig = serde_yaml::from_str(&raw)
        .with_context(|| format!("invalid YAML in {}", path.display()))?;
    validate_config(&cfg).with_context(|| format!("invalid config in {}", path.display()))?;

    if cfg.auth.token.trim().is_empty() {
        let token = generate_token_hex();
        cfg.auth.token = token.clone();
        // Replace empty token line inside the `auth:` section when possible so comments are preserved
        let updated = replace_auth_token_in_yaml(&raw, &token)
            .unwrap_or_else(|| serde_yaml::to_string(&cfg).unwrap_or_else(|_| raw.clone()));
        write_config_atomic_secure(path, &updated)
            .with_context(|| format!("failed to persist generated token to {}", path.display()))?;
        info!(path = %path.display(), "generated and saved new pre-shared token");
    }

    Ok(cfg)
}

fn replace_auth_token_in_yaml(raw: &str, token: &str) -> Option<String> {
    let mut in_auth = false;
    let mut replaced = false;
    let mut out = Vec::new();
    for line in raw.lines() {
        let trimmed = line.trim();
        let is_top_level = !line.starts_with(' ') && !line.starts_with('\t') && !trimmed.is_empty() && !trimmed.starts_with('#');
        if is_top_level {
            let key = trimmed.split('#').next().unwrap_or("").trim();
            in_auth = key == "auth:";
        }
        if in_auth && !replaced && (line.starts_with(' ') || line.starts_with('\t')) {
            let without_comment = trimmed.split('#').next().unwrap_or("").trim();
            if let Some(rest) = without_comment.strip_prefix("token:") {
                let val = rest.trim().trim_matches('"').trim_matches('\'');
                if val.is_empty() {
                    let indent_len = line.len() - line.trim_start().len();
                    let indent = &line[..indent_len];
                    out.push(format!("{}token: \"{}\"", indent, token));
                    replaced = true;
                    continue;
                }
            }
        }
        out.push(line.to_string());
    }
    if replaced {
        let mut joined = out.join("\n");
        if raw.ends_with('\n') {
            joined.push('\n');
        }
        Some(joined)
    } else {
        None
    }
}

fn write_config_atomic_secure(path: &Path, content: &str) -> Result<()> {
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    let file_name = path
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("config.yaml");
    let tmp_path = parent.join(format!(".{}.{}.tmp", file_name, std::process::id()));

    #[cfg(unix)]
    {
        use std::io::Write;
        use std::os::unix::fs::OpenOptionsExt;
        let mut f = std::fs::OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .mode(0o600)
            .open(&tmp_path)?;
        f.write_all(content.as_bytes())?;
        f.sync_all()?;
    }
    #[cfg(not(unix))]
    {
        std::fs::write(&tmp_path, content)?;
    }

    std::fs::rename(&tmp_path, path)?;
    Ok(())
}

pub fn validate_config(cfg: &AppConfig) -> Result<()> {
    anyhow::ensure!(
        cfg.touchpad.default_sensitivity.is_finite() && cfg.touchpad.default_sensitivity > 0.0,
        "touchpad.default_sensitivity must be a positive finite number"
    );
    anyhow::ensure!(cfg.groups.len() <= 64, "too many groups (max 64)");
    let mut group_ids = HashSet::new();
    let mut action_ids = HashSet::new();
    for group in &cfg.groups {
        anyhow::ensure!(!group.id.trim().is_empty(), "group id cannot be empty");
        anyhow::ensure!(
            group_ids.insert(group.id.clone()),
            "duplicate group id: {}",
            group.id
        );
        anyhow::ensure!(
            group.items.len() <= 128,
            "too many actions in group {}",
            group.id
        );
        for item in &group.items {
            anyhow::ensure!(!item.id.trim().is_empty(), "action id cannot be empty");
            anyhow::ensure!(
                action_ids.insert(item.id.clone()),
                "duplicate action id: {}",
                item.id
            );
            anyhow::ensure!(
                !item.label.trim().is_empty(),
                "action {} label cannot be empty",
                item.id
            );
            validate_action(&item.action, 0).with_context(|| format!("action {}", item.id))?;
        }
    }
    Ok(())
}

const MAX_SEQUENCE_DEPTH: usize = 8;

fn validate_action(action: &ActionSpec, depth: usize) -> Result<()> {
    anyhow::ensure!(
        depth <= MAX_SEQUENCE_DEPTH,
        "action sequence nesting too deep (max {})",
        MAX_SEQUENCE_DEPTH
    );
    match action {
        ActionSpec::OpenUrl { url } => {
            anyhow::ensure!(!url.trim().is_empty(), "url cannot be empty")
        }
        ActionSpec::Hotkey { keys } => {
            anyhow::ensure!(!keys.is_empty(), "hotkey needs at least one key")
        }
        ActionSpec::Shell {
            macos,
            windows,
            command,
        } => anyhow::ensure!(
            [macos, windows, command]
                .iter()
                .any(|v| v.as_deref().is_some_and(|s| !s.trim().is_empty())),
            "shell needs a command"
        ),
        ActionSpec::Media { command } => {
            anyhow::ensure!(!command.trim().is_empty(), "media command cannot be empty")
        }
        ActionSpec::Sequence { steps } => {
            anyhow::ensure!(!steps.is_empty(), "sequence needs at least one step");
            anyhow::ensure!(steps.len() <= 32, "sequence has too many steps (max 32)");
            for step in steps {
                validate_action(step, depth + 1)?;
            }
        }
    }
    Ok(())
}

/// Watch `path` (following symlinks if any) for changes and publish validated snapshots over `tx`.
pub fn spawn_config_watcher(path: PathBuf, tx: watch::Sender<Arc<ConfigSnapshot>>) -> Result<()> {
    let canonical = std::fs::canonicalize(&path).unwrap_or_else(|_| path.clone());
    let watch_dir = canonical
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."))
        .to_path_buf();
    let orig_dir = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .map(Path::to_path_buf);

    let mut target_names = HashSet::new();
    if let Some(n) = canonical.file_name() {
        target_names.insert(n.to_os_string());
    }
    if let Some(n) = path.file_name() {
        target_names.insert(n.to_os_string());
    }

    let (notify_tx, mut notify_rx) = tokio::sync::mpsc::channel::<()>(16);

    let mut watcher: RecommendedWatcher =
        notify::recommended_watcher(move |res: std::result::Result<Event, notify::Error>| {
            if let Ok(event) = res {
                let matches = event.paths.iter().any(|p| {
                    p.file_name()
                        .map(|n| target_names.is_empty() || target_names.contains(n))
                        .unwrap_or(true)
                });
                if matches {
                    let _ = notify_tx.try_send(());
                }
            }
        })?;

    watcher.watch(&watch_dir, RecursiveMode::NonRecursive)?;
    if let Some(ref od) = orig_dir {
        if od != &watch_dir && od.exists() {
            let _ = watcher.watch(od, RecursiveMode::NonRecursive);
        }
    }

    tokio::spawn(async move {
        // Keep watcher alive inside this task
        let _watcher = watcher;
        let mut version: u64 = 1;

        while notify_rx.recv().await.is_some() {
            // Debounce rapid editor writes
            tokio::time::sleep(Duration::from_millis(250)).await;
            while notify_rx.try_recv().is_ok() {}

            match std::fs::read_to_string(&path)
                .with_context(|| format!("read {}", path.display()))
                .and_then(|s| serde_yaml::from_str::<AppConfig>(&s).context("parse YAML"))
            {
                Ok(mut new_cfg) => {
                    if let Err(err) = validate_config(&new_cfg) {
                        warn!(
                            ?err,
                            "config.yaml validation failed; keeping previous valid config"
                        );
                        continue;
                    }
                    // Preserve existing token if user accidentally cleared it during hot edit
                    if new_cfg.auth.token.trim().is_empty() {
                        new_cfg.auth.token = tx.borrow().config.auth.token.clone();
                    }
                    version += 1;
                    let snap = Arc::new(ConfigSnapshot::from_config(version, new_cfg));
                    let _ = tx.send(snap);
                    info!(version, path = %path.display(), "config.yaml hot-reloaded");
                }
                Err(err) => {
                    warn!(
                        ?err,
                        "config.yaml reload failed; keeping previous valid config"
                    );
                }
            }
        }
    });

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn item(id: &str) -> ActionItem {
        ActionItem {
            id: id.into(),
            label: "Test".into(),
            icon: "zap".into(),
            accent: "cyan".into(),
            action: ActionSpec::Hotkey {
                keys: vec!["cmd".into(), "k".into()],
            },
        }
    }

    #[test]
    fn rejects_duplicate_action_ids() {
        let cfg = AppConfig {
            groups: vec![ActionGroup {
                id: "g".into(),
                name: "G".into(),
                items: vec![item("same"), item("same")],
            }],
            ..Default::default()
        };
        assert!(validate_config(&cfg).is_err());
    }

    #[test]
    fn accepts_nested_sequence() {
        let cfg = AppConfig {
            groups: vec![ActionGroup {
                id: "g".into(),
                name: "G".into(),
                items: vec![ActionItem {
                    id: "seq".into(),
                    label: "Sequence".into(),
                    icon: "zap".into(),
                    accent: "cyan".into(),
                    action: ActionSpec::Sequence {
                        steps: vec![
                            ActionSpec::Hotkey {
                                keys: vec!["cmd".into(), "l".into()],
                            },
                            ActionSpec::OpenUrl {
                                url: "https://example.com".into(),
                            },
                        ],
                    },
                }],
            }],
            ..Default::default()
        };
        assert!(validate_config(&cfg).is_ok());
    }

    #[test]
    fn bundled_default_configs_are_valid() {
        for raw in [
            include_str!("../../../config.example.yaml"),
            include_str!("../../../config.windows.example.yaml"),
        ] {
            let cfg: AppConfig = serde_yaml::from_str(raw).expect("valid YAML");
            validate_config(&cfg).expect("valid config");
        }
    }
}
