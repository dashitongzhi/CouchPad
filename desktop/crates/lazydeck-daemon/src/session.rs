use crate::actions::execute_action;
use crate::config::ConfigSnapshot;
use anyhow::Result;
use lazydeck_input::InputBackend;
use lazydeck_protocol::{
    generate_nonce_hex, read_frame, verify_hmac_hex, write_frame, ActionResultPayload,
    AuthChallengePayload, AuthResultPayload, Frame, MouseButtonAction, MouseButtonKind,
    PROTOCOL_VERSION,
};
use lazydeck_transport::IncomingConnection;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::Duration;
use tokio::sync::watch;
use tracing::{debug, info, warn};

const AUTH_TIMEOUT: Duration = Duration::from_secs(6);
const SESSION_IDLE_TIMEOUT: Duration = Duration::from_secs(20);
static ACTIVE_SESSIONS: AtomicUsize = AtomicUsize::new(0);

static LEGACY_SESSIONS: AtomicUsize = AtomicUsize::new(0);

struct SessionCounterGuard {
    legacy: bool,
}
impl Drop for SessionCounterGuard {
    fn drop(&mut self) {
        if self.legacy {
            LEGACY_SESSIONS.fetch_sub(1, Ordering::Relaxed);
        }
        let remaining = ACTIVE_SESSIONS.fetch_sub(1, Ordering::Relaxed) - 1;
        info!(
            active_sessions = remaining,
            legacy_sessions = LEGACY_SESSIONS.load(Ordering::Relaxed),
            "authenticated session closed"
        );
    }
}

// A cable pull or transport change during a drag or voice hold must not leave OS keys down.
struct HeldButtons<'a> {
    input: &'a dyn InputBackend,
    buttons: Vec<MouseButtonKind>,
    voice_held: bool,
}

impl Drop for HeldButtons<'_> {
    fn drop(&mut self) {
        for button in self.buttons.drain(..) {
            let _ = self.input.mouse_button(button, MouseButtonAction::Up);
        }
        if self.voice_held {
            self.voice_held = false;
            let _ = self.input.send_media("voice_hold_up");
        }
    }
}

pub(crate) const WRITE_TIMEOUT: Duration = Duration::from_secs(10);

async fn write_frame_timed<W: tokio::io::AsyncWrite + Unpin>(
    writer: &mut W,
    frame: &Frame,
) -> Result<()> {
    tokio::time::timeout(WRITE_TIMEOUT, write_frame(writer, frame)).await??;
    Ok(())
}

pub async fn handle_session(
    mut conn: IncomingConnection,
    input: Arc<Box<dyn InputBackend>>,
    mut config_rx: watch::Receiver<Arc<ConfigSnapshot>>,
    host_name: String,
) {
    let channel = conn.channel.as_str();
    let peer = conn.peer_label.clone();
    info!(channel, peer = %peer, "session connected, starting auth handshake");

    if let Err(err) = run_session(&mut conn, input, &mut config_rx, &host_name).await {
        info!(channel, peer = %peer, reason = %err, "session ended");
    } else {
        info!(channel, peer = %peer, "session closed cleanly");
    }

    if let Some(tx) = conn.on_close.take() {
        let _ = tx.send(());
    }
}

async fn run_session(
    conn: &mut IncomingConnection,
    input: Arc<Box<dyn InputBackend>>,
    config_rx: &mut watch::Receiver<Arc<ConfigSnapshot>>,
    host_name: &str,
) -> Result<()> {
    let nonce = generate_nonce_hex();
    let os_name = std::env::consts::OS.to_string();

    write_frame_timed(
        &mut conn.stream,
        &Frame::AuthChallenge(AuthChallengePayload {
            nonce: nonce.clone(),
            proto: PROTOCOL_VERSION,
            host: host_name.to_owned(),
            os: os_name.clone(),
        }),
    )
    .await?;

    // Wait for AUTH_RESPONSE within timeout
    let auth_frame = tokio::time::timeout(AUTH_TIMEOUT, read_frame(&mut conn.stream)).await??;
    let Some(Frame::AuthResponse(resp)) = auth_frame else {
        let _ = write_frame_timed(
            &mut conn.stream,
            &Frame::AuthResult(AuthResultPayload {
                host: String::new(),
                os: String::new(),
                ok: false,
                error: Some("expected auth_response".into()),
            }),
        )
        .await;
        anyhow::bail!("unexpected frame before auth");
    };

    let current_token = config_rx.borrow().config.auth.token.clone();
    // v1 clients predate client_nonce. A failed v2 exchange never retries as v1.
    let context = match resp.client_nonce.as_deref() {
        Some(random) => {
            anyhow::ensure!(random.len() == 64 && random.bytes().all(|b| b.is_ascii_hexdigit()));
            Some(format!("{nonce}:{random}"))
        }
        None => None,
    };
    let challenge = context
        .as_ref()
        .map(|c| format!("LD2:auth:{c}"))
        .unwrap_or(nonce);
    if !verify_hmac_hex(&current_token, &challenge, &resp.hmac) {
        warn!(peer = %conn.peer_label, client = %resp.client, "auth rejected: invalid token");
        let _ = write_frame_timed(
            &mut conn.stream,
            &Frame::AuthResult(AuthResultPayload {
                host: String::new(),
                os: String::new(),
                ok: false,
                error: Some("invalid_token".into()),
            }),
        )
        .await;
        anyhow::bail!("invalid token");
    }

    let active = ACTIVE_SESSIONS.fetch_add(1, Ordering::Relaxed) + 1;
    let legacy = context.is_none();
    if legacy {
        LEGACY_SESSIONS.fetch_add(1, Ordering::Relaxed);
    }
    let _session_guard = SessionCounterGuard { legacy };
    info!(
        channel = conn.channel.as_str(),
        peer = %conn.peer_label,
        client = %resp.client,
        active_sessions = active,
        legacy_sessions = LEGACY_SESSIONS.load(Ordering::Relaxed),
        encrypted = context.is_some(),
        "client authenticated"
    );

    let mut outbound = crate::records::Channel::new(&current_token, "server", context.as_deref());
    let mut inbound = crate::records::Channel::new(&current_token, "client", context.as_deref());
    outbound
        .send(
            &mut conn.stream,
            &Frame::AuthResult(AuthResultPayload {
                host: host_name.to_string(),
                os: os_name,
                ok: true,
                error: None,
            }),
        )
        .await?;

    // Send initial config snapshot (with current audio input devices)
    let initial_snap = config_rx.borrow_and_update().clone();
    if initial_snap.config.auth.token != current_token {
        anyhow::bail!("auth token rotated during handshake");
    }
    let initial_sync = initial_snap.to_sync_payload(
        input.list_audio_inputs(),
        input
            .list_audio_input_devices()
            .into_iter()
            .map(|d| d.to_protocol())
            .collect(),
    );
    outbound
        .send(&mut conn.stream, &Frame::ConfigSync(initial_sync))
        .await?;

    let mut held = HeldButtons {
        input: input.as_ref().as_ref(),
        buttons: Vec::new(),
        voice_held: false,
    };
    let (mut reader, mut writer) = tokio::io::split(&mut conn.stream);
    // Preserve partial frames while hot reloads interleave with fragmented input.
    let mut next_frame = Box::pin(inbound.receive(&mut reader));
    let idle_sleep = tokio::time::sleep(SESSION_IDLE_TIMEOUT);
    tokio::pin!(idle_sleep);
    loop {
        tokio::select! {
            _ = &mut idle_sleep => {
                anyhow::bail!("session idle timeout ({}s)", SESSION_IDLE_TIMEOUT.as_secs());
            }
            read_res = &mut next_frame => {
                drop(next_frame);
                next_frame = Box::pin(inbound.receive(&mut reader));
                let Some(frame) = read_res? else {
                    return Ok(());
                };
                idle_sleep.as_mut().reset(tokio::time::Instant::now() + SESSION_IDLE_TIMEOUT);
                match frame {
                    Frame::MouseMove { dx, dy } => {
                        if let Err(err) = input.mouse_move(dx, dy) {
                            debug!(?err, "mouse_move failed");
                        }
                    }
                    Frame::MouseButton { button, action } => {
                        if let Err(err) = input.mouse_button(button, action) {
                            debug!(?err, "mouse_button failed");
                        } else {
                            held.buttons.retain(|b| *b != button);
                            if action == MouseButtonAction::Down {
                                held.buttons.push(button);
                            }
                        }
                    }
                    Frame::MouseScroll { dx, dy } => {
                        if let Err(err) = input.mouse_scroll(dx, dy) {
                            debug!(?err, "mouse_scroll failed");
                        }
                    }
                    Frame::Ping(ts) => {
                        outbound.send(&mut writer, &Frame::Pong(ts)).await?;
                    }
                    Frame::Pong(_) => {}
                    Frame::ActionTrigger(req) => {
                        let result = match req.id.as_str() {
                            "__gesture_mission_control" => {
                                match input.send_media("mission_control") {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__gesture_app_expose" => {
                                match input.send_media("app_expose") {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__gesture_show_desktop" => {
                                match input.send_media("show_desktop") {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__gesture_space_left" => {
                                let keys = if cfg!(windows) { vec!["win".into(), "ctrl".into(), "left".into()] } else { vec!["ctrl".into(), "left".into()] };
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__gesture_space_right" => {
                                let keys = if cfg!(windows) { vec!["win".into(), "ctrl".into(), "right".into()] } else { vec!["ctrl".into(), "right".into()] };
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__gesture_zoom_in" => {
                                let keys = vec!["mod".into(), "=".into()];
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__gesture_zoom_out" => {
                                let keys = vec!["mod".into(), "-".into()];
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__gesture_lookup" => {
                                let keys = if cfg!(windows) { vec!["win".into(), "s".into()] } else { vec!["ctrl".into(), "cmd".into(), "d".into()] };
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__gesture_spotlight" => {
                                let keys = if cfg!(windows) { vec!["win".into(), "s".into()] } else { vec!["cmd".into(), "space".into()] };
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__key_esc" => {
                                let keys = vec!["esc".into()];
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__key_return" => {
                                let keys = vec!["return".into()];
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__key_backspace" => {
                                let keys = vec!["backspace".into()];
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__key_space" => {
                                let keys = vec!["space".into()];
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__key_tab" => {
                                let keys = vec!["tab".into()];
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__key_capslock" => {
                                let keys = vec!["capslock".into()];
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__key_up" | "__key_down" | "__key_left" | "__key_right" => {
                                let k = req.id.trim_start_matches("__key_").to_string();
                                match input.send_hotkey(&[k]) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            id if id.starts_with("__set_audio_input:") => {
                                let dev = id.trim_start_matches("__set_audio_input:");
                                match input.set_audio_input_detailed(dev) {
                                    Ok(outcome) => {
                                        if outcome.should_refresh_devices() {
                                            let sync = config_rx.borrow().to_sync_payload(
                                                input.list_audio_inputs(),
                                                input
                                                    .list_audio_input_devices()
                                                    .into_iter()
                                                    .map(|d| d.to_protocol())
                                                    .collect(),
                                            );
                                            outbound.send(&mut writer, &Frame::ConfigSync(sync)).await?;
                                        }
                                        ActionResultPayload {
                                            req_id: req.req_id,
                                            ok: true,
                                            message: outcome.message(),
                                        }
                                    }
                                    Err(err) => {
                                        let sync = config_rx.borrow().to_sync_payload(
                                            input.list_audio_inputs(),
                                            input
                                                .list_audio_input_devices()
                                                .into_iter()
                                                .map(|d| d.to_protocol())
                                                .collect(),
                                        );
                                        outbound.send(&mut writer, &Frame::ConfigSync(sync)).await?;
                                        ActionResultPayload {
                                            req_id: req.req_id,
                                            ok: false,
                                            message: err.to_string(),
                                        }
                                    }
                                }
                            }
                            "__voice_hold_down" => {
                                match input.send_media("voice_hold_down") {
                                    Ok(()) => {
                                        held.voice_held = true;
                                        ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() }
                                    }
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__voice_hold_up" => {
                                held.voice_held = false;
                                match input.send_media("voice_hold_up") {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            id if id.starts_with("__hk:") => {
                                let raw = &id["__hk:".len()..];
                                let keys: Vec<String> = raw
                                    .split('+')
                                    .map(|s| s.trim().to_string())
                                    .filter(|s| !s.is_empty())
                                    .collect();
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            _ => {
                                let spec = config_rx.borrow().action_index.get(&req.id).cloned();
                                match spec {
                                    Some(s) => match execute_action(&req.id, &s, input.as_ref().as_ref()).await {
                                        Ok(()) => ActionResultPayload {
                                            req_id: req.req_id,
                                            ok: true,
                                            message: String::new(),
                                        },
                                        Err(err) => ActionResultPayload {
                                            req_id: req.req_id,
                                            ok: false,
                                            message: err.to_string(),
                                        },
                                    },
                                    None => ActionResultPayload {
                                        req_id: req.req_id,
                                        ok: false,
                                        message: format!("unknown action id: {}", req.id),
                                    },
                                }
                            }
                        };
                        outbound.send(&mut writer, &Frame::ActionResult(result)).await?;
                    }
                    Frame::KeyText(p) => {
                        if let Err(err) = input.send_text(&p.text) {
                            debug!(?err, "send_text failed");
                        }
                    }
                    other => {
                        debug!(?other, "ignoring unexpected client frame");
                    }
                }
            }
            cfg_changed = config_rx.changed() => {
                if cfg_changed.is_err() || config_rx.borrow().config.auth.token != current_token {
                    return Ok(());
                }
                {
                    let sync = config_rx.borrow().to_sync_payload(
                        input.list_audio_inputs(),
                        input
                            .list_audio_input_devices()
                            .into_iter()
                            .map(|d| d.to_protocol())
                            .collect(),
                    );
                    outbound.send(&mut writer, &Frame::ConfigSync(sync)).await?;
                }
            }
        }
    }
}
