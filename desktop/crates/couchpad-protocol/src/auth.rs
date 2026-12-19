use hmac::{Hmac, Mac};
use rand::RngCore;
use sha2::Sha256;

type HmacSha256 = Hmac<Sha256>;

/// Generate a 32-byte cryptographically random hex string (64 chars).
pub fn generate_nonce_hex() -> String {
    let mut buf = [0u8; 32];
    rand::thread_rng().fill_bytes(&mut buf);
    hex::encode(buf)
}

/// Generate a 32-byte pre-shared token as hex (64 chars).
pub fn generate_token_hex() -> String {
    generate_nonce_hex()
}

/// Compute lowercase hex HMAC-SHA256(key = token, msg = nonce).
pub fn compute_hmac_hex(token: &str, nonce: &str) -> String {
    let mut mac = HmacSha256::new_from_slice(token.as_bytes())
        .expect("HMAC-SHA256 accepts keys of any length");
    mac.update(nonce.as_bytes());
    hex::encode(mac.finalize().into_bytes())
}

/// Constant-time verification of candidate hex HMAC against expected HMAC-SHA256(token, nonce).
pub fn verify_hmac_hex(token: &str, nonce: &str, candidate_hex: &str) -> bool {
    let Ok(candidate_bytes) = hex::decode(candidate_hex.trim()) else {
        return false;
    };
    let mut mac = HmacSha256::new_from_slice(token.as_bytes())
        .expect("HMAC-SHA256 accepts keys of any length");
    mac.update(nonce.as_bytes());
    mac.verify_slice(&candidate_bytes).is_ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hmac_roundtrip_and_reject_invalid() {
        let token = generate_token_hex();
        let nonce = generate_nonce_hex();
        assert_eq!(token.len(), 64);
        assert_eq!(nonce.len(), 64);

        let sig = compute_hmac_hex(&token, &nonce);
        assert!(verify_hmac_hex(&token, &nonce, &sig));
        assert!(!verify_hmac_hex("wrong-token", &nonce, &sig));
        assert!(!verify_hmac_hex(&token, "wrong-nonce", &sig));
        assert!(!verify_hmac_hex(&token, &nonce, "not-hex!!"));
    }
}
