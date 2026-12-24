//! YubiKey HMAC-SHA1 challenge-response support.
//!
//! Implements the YubiKey OTP HID feature-report protocol used by KeePass /
//! KeePassXC for challenge-response: a challenge is sent to a configured
//! slot (1 or 2) and the device replies with HMAC-SHA1(secret, challenge).
//! The response can be used as an additional key component for a database.

#[cfg(not(any(target_os = "android", target_os = "ios")))]
use hidapi::HidApi;

const YUBICO_VID: u16 = 0x1050;
const REPORT_SIZE: usize = 64;
const HMAC_LEN: usize = 20;
/// 4-byte feature-report header (report id, slot, reserved, length).
const CHALLENGE_OFFSET: usize = 4;
pub const MAX_CHALLENGE: usize = REPORT_SIZE - CHALLENGE_OFFSET;

/// Information about a detected YubiKey.
#[derive(Clone, Debug)]
pub struct YubiKeyInfo {
    pub path: String,
    pub product: String,
    pub serial: String,
}

#[cfg(not(any(target_os = "android", target_os = "ios")))]
fn open_api() -> Result<HidApi, String> {
    HidApi::new().map_err(|e| format!("initialize HID: {e}"))
}

/// List connected YubiKeys.
#[cfg(not(any(target_os = "android", target_os = "ios")))]
pub fn list_devices() -> Result<Vec<YubiKeyInfo>, String> {
    let api = open_api()?;
    let mut out = Vec::new();
    for info in api.device_list() {
        if info.vendor_id() != YUBICO_VID { continue; }
        out.push(YubiKeyInfo {
            path: info.path().to_string_lossy().into_owned(),
            product: info.product_string().unwrap_or("YubiKey").to_string(),
            serial: info.serial_number().unwrap_or("").to_string(),
        });
    }
    Ok(out)
}

#[cfg(any(target_os = "android", target_os = "ios"))]
pub fn list_devices() -> Result<Vec<YubiKeyInfo>, String> {
    Ok(Vec::new())
}

/// Perform HMAC-SHA1 challenge-response on the given slot (1 or 2).
#[cfg(any(target_os = "android", target_os = "ios"))]
pub fn challenge_response(_slot: u8, _challenge: &[u8]) -> Result<Vec<u8>, String> {
    Err("YubiKey HID challenge-response is not supported on this platform".into())
}

/// Perform HMAC-SHA1 challenge-response on the given slot (1 or 2).
#[cfg(not(any(target_os = "android", target_os = "ios")))]
pub fn challenge_response(slot: u8, challenge: &[u8]) -> Result<Vec<u8>, String> {
    if slot != 1 && slot != 2 { return Err("slot must be 1 or 2".into()); }
    if challenge.is_empty() || challenge.len() > MAX_CHALLENGE {
        return Err(format!("challenge length must be 1..{MAX_CHALLENGE}"));
    }
    let api = open_api()?;
    let device = api
        .device_list()
        .find(|i| i.vendor_id() == YUBICO_VID)
        .ok_or("no YubiKey found")?;
    let handle = device.open_device(&api).map_err(|e| format!("open YubiKey: {e}"))?;

    // YubiKey HMAC feature report: report id 0x00, slot, reserved,
    // challenge length, then challenge bytes, zero-padded to 64 bytes.
    let mut report = vec![0u8; REPORT_SIZE];
    report[1] = slot;
    report[3] = challenge.len() as u8;
    report[CHALLENGE_OFFSET..CHALLENGE_OFFSET + challenge.len()].copy_from_slice(challenge);
    handle.send_feature_report(&report).map_err(|e| format!("YubiKey challenge: {e}"))?;

    let mut reply = vec![0u8; REPORT_SIZE + 1];
    reply[0] = 0x00;
    let read = handle.get_feature_report(&mut reply).map_err(|e| format!("YubiKey response: {e}"))?;
    if read < HMAC_LEN + 1 { return Err("short YubiKey response".into()); }
    Ok(reply[1..=HMAC_LEN].to_vec())
}

/// Derive a 32-byte key component from a challenge-response result.
pub fn response_to_key(response: &[u8]) -> [u8; 32] {
    use sha2::{Digest, Sha256};
    let mut hasher = Sha256::new();
    hasher.update(response);
    let digest = hasher.finalize();
    let mut key = [0u8; 32];
    key.copy_from_slice(&digest);
    key
}

/// Generate a random challenge suitable for enrollment.
pub fn new_challenge() -> Vec<u8> {
    crate::core::crypto::random_bytes(32)
}
