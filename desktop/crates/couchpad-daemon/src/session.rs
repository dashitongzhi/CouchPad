use crate::actions::execute_action;
use crate::config::ConfigSnapshot;
use anyhow::Result;
use couchpad_input::InputBackend;
use couchpad_protocol::{
    generate_nonce_hex, read_frame, verify_hmac_hex, write_frame, ActionResultPayload,
    AuthChallengePayload, AuthResultPayload, Frame, PROTOCOL_VERSION,
};
use couchpad_transport::IncomingConnection;
use std::sync::Arc;
use std::time::Duration;
use tokio::sync::watch;
use tracing::{debug, info, warn};

const AUTH_TIMEOUT: Duration = Duration::from_secs(6);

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

    write_frame(
        &mut conn.stream,
        &Frame::AuthChallenge(AuthChallengePayload {
            nonce: nonce.clone(),
            proto: PROTOCOL_VERSION,
            host: host_name.to_string(),
            os: os_name,
        }),
    )
    .await?;

    // Wait for AUTH_RESPONSE within timeout
    let auth_frame = tokio::time::timeout(AUTH_TIMEOUT, read_frame(&mut conn.stream)).await??;
    let Some(Frame::AuthResponse(resp)) = auth_frame else {
        let _ = write_frame(
            &mut conn.stream,
            &Frame::AuthResult(AuthResultPayload {
                ok: false,
                error: Some("expected auth_response".into()),
            }),
        )
        .await;
        anyhow::bail!("unexpected frame before auth");
    };

    let current_token = config_rx.borrow().config.auth.token.clone();
    if !verify_hmac_hex(&current_token, &nonce, &resp.hmac) {
        warn!(peer = %conn.peer_label, client = %resp.client, "auth rejected: invalid token");
        let _ = write_frame(
            &mut conn.stream,
            &Frame::AuthResult(AuthResultPayload {
                ok: false,
                error: Some("invalid_token".into()),
            }),
        )
        .await;
        anyhow::bail!("invalid token");
    }

    info!(
        channel = conn.channel.as_str(),
        peer = %conn.peer_label,
        client = %resp.client,
        "client authenticated"
    );

    write_frame(
        &mut conn.stream,
        &Frame::AuthResult(AuthResultPayload {
            ok: true,
            error: None,
        }),
    )
    .await?;

    // Send initial config snapshot (with current Mac audio input devices)
    let initial_sync = config_rx
        .borrow_and_update()
        .to_sync_payload(input.list_audio_inputs());
    write_frame(&mut conn.stream, &Frame::ConfigSync(initial_sync)).await?;

    // Main event loop
    loop {
        tokio::select! {
            read_res = read_frame(&mut conn.stream) => {
                let Some(frame) = read_res? else {
                    return Ok(());
                };
                match frame {
                    Frame::MouseMove { dx, dy } => {
                        if let Err(err) = input.mouse_move(dx, dy) {
                            debug!(?err, "mouse_move failed");
                        }
                    }
                    Frame::MouseButton { button, action } => {
                        if let Err(err) = input.mouse_button(button, action) {
                            debug!(?err, "mouse_button failed");
                        }
                    }
                    Frame::MouseScroll { dx, dy } => {
                        if let Err(err) = input.mouse_scroll(dx, dy) {
                            debug!(?err, "mouse_scroll failed");
                        }
                    }
                    Frame::Ping(ts) => {
                        write_frame(&mut conn.stream, &Frame::Pong(ts)).await?;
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
                                let keys = vec!["ctrl".into(), "left".into()];
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__gesture_space_right" => {
                                let keys = vec!["ctrl".into(), "right".into()];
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
                                let keys = vec!["ctrl".into(), "cmd".into(), "d".into()];
                                match input.send_hotkey(&keys) {
                                    Ok(()) => ActionResultPayload { req_id: req.req_id, ok: true, message: String::new() },
                                    Err(err) => ActionResultPayload { req_id: req.req_id, ok: false, message: err.to_string() },
                                }
                            }
                            "__gesture_spotlight" => {
                                let keys = vec!["cmd".into(), "space".into()];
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
                                match input.set_audio_input(dev) {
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
                        write_frame(&mut conn.stream, &Frame::ActionResult(result)).await?;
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
            changed = config_rx.changed() => {
                if changed.is_ok() {
                    let sync = config_rx.borrow().to_sync_payload(input.list_audio_inputs());
                    write_frame(&mut conn.stream, &Frame::ConfigSync(sync)).await?;
                }
            }
        }
    }
}
