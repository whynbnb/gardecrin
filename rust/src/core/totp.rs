use hmac::{Hmac, Mac};
use sha1::Sha1;
use sha2::{Sha256, Sha512};
use url::Url;

#[derive(Clone, Debug, Default)]
pub struct OtpConfig {
    pub secret: Vec<u8>,
    pub digits: u32,
    pub period: u64,
    pub algorithm: String,
    pub steam: bool,
}

impl OtpConfig {
    pub fn from_uri(uri: &str) -> Option<Self> {
        let url = Url::parse(uri).ok()?;
        if url.scheme() != "otpauth" {
            return None;
        }
        let secret_param = url.query_pairs().find(|(k, _)| k == "secret")?.1.into_owned();
        let secret = decode_base32(&secret_param)?;
        let digits = url
            .query_pairs()
            .find(|(k, _)| k == "digits")
            .and_then(|(_, v)| v.parse().ok())
            .unwrap_or(6);
        let period = url
            .query_pairs()
            .find(|(k, _)| k == "period")
            .and_then(|(_, v)| v.parse().ok())
            .unwrap_or(30);
        let algorithm = url
            .query_pairs()
            .find(|(k, _)| k == "algorithm")
            .map(|(_, v)| v.into_owned())
            .unwrap_or_else(|| "SHA1".into());
        let steam = uri.to_ascii_lowercase().contains("steam") || algorithm.eq_ignore_ascii_case("steam");
        Some(Self {
            secret,
            digits,
            period,
            algorithm: if steam { "SHA1".into() } else { algorithm },
            steam,
        })
    }

    pub fn from_legacy(seed: &str, settings: &str) -> Option<Self> {
        let secret = decode_base32(seed)?;
        let parts: Vec<&str> = settings.split(';').collect();
        let period = parts.first().and_then(|s| s.parse().ok()).unwrap_or(30);
        let digits = parts.get(1).and_then(|s| s.parse().ok()).unwrap_or(6);
        let algorithm = match parts.get(2).map(|s| s.to_ascii_uppercase()) {
            Some(v) if v.starts_with('S') && v.len() > 1 => "SHA256".into(),
            _ => "SHA1".into(),
        };
        Some(Self { secret, digits, period, algorithm, steam: parts.get(2) == Some(&"S") })
    }
}

pub fn decode_base32(input: &str) -> Option<Vec<u8>> {
    let mut bits: u32 = 0;
    let mut bit_count: u32 = 0;
    let mut out = Vec::new();
    for ch in input.chars() {
        if ch.is_whitespace() || ch == '=' || ch == '-' {
            continue;
        }
        let c = ch.to_ascii_uppercase() as u8;
        let v = match c {
            b'A'..=b'Z' => c - b'A',
            b'2'..=b'7' => c - b'2' + 26,
            // Reject invalid characters instead of silently decoding a
            // different secret and producing wrong TOTP codes.
            _ => return None,
        };
        bits = (bits << 5) | v as u32;
        bit_count += 5;
        while bit_count >= 8 {
            bit_count -= 8;
            out.push(((bits >> bit_count) & 0xff) as u8);
        }
    }
    if out.is_empty() {
        return None;
    }
    Some(out)
}

fn canonical_algorithm(algorithm: &str) -> String {
    algorithm
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .collect::<String>()
        .to_ascii_lowercase()
}

fn hmac(algorithm: &str, key: &[u8], counter: u64) -> Vec<u8> {
    let msg = counter.to_be_bytes();
    let algo = canonical_algorithm(algorithm);
    if algo.contains("sha256") {
        let mut mac = Hmac::<Sha256>::new_from_slice(key).expect("hmac key");
        mac.update(&msg);
        mac.finalize().into_bytes().to_vec()
    } else if algo.contains("sha512") {
        let mut mac = Hmac::<Sha512>::new_from_slice(key).expect("hmac key");
        mac.update(&msg);
        mac.finalize().into_bytes().to_vec()
    } else {
        let mut mac = Hmac::<Sha1>::new_from_slice(key).expect("hmac key");
        mac.update(&msg);
        mac.finalize().into_bytes().to_vec()
    }
}

pub fn hotp(config: &OtpConfig, counter: u64) -> String {
    let digest = hmac(&config.algorithm, &config.secret, counter);
    let offset = (digest.last().copied().unwrap_or(0) & 0x0f) as usize;
    let binary = u32::from_be_bytes([
        digest[offset] & 0x7f,
        digest[offset + 1],
        digest[offset + 2],
        digest[offset + 3],
    ]);
    if config.steam {
        const ALPHABET: &[u8] = b"23456789BCDFGHJKMNPQRTVWXY";
        let mut value = binary;
        let mut out = String::new();
        for _ in 0..5 {
            out.push(ALPHABET[(value % ALPHABET.len() as u32) as usize] as char);
            value /= ALPHABET.len() as u32;
        }
        return out;
    }
    let modulus = 10u32.pow(config.digits.clamp(1, 9));
    format!("{:0width$}", binary % modulus, width = config.digits as usize)
}

pub fn totp(config: &OtpConfig, at: u64) -> String {
    let counter = at / config.period.max(1);
    hotp(config, counter)
}

pub fn remaining(config: &OtpConfig, at: u64) -> u64 {
    config.period.max(1) - (at % config.period.max(1))
}

pub fn config_for_fields(fields: &[(String, String)]) -> Option<OtpConfig> {
    let get = |key: &str| fields.iter().find(|(k, _)| k == key).map(|(_, v)| v.as_str());
    if let Some(uri) = get("otp") {
        if let Some(c) = OtpConfig::from_uri(uri) {
            return Some(c);
        }
    }
    if let Some(seed) = get("TOTP Seed") {
        // KeePassXC treats a missing settings field as the 30s/6-digit default.
        if let Some(c) = OtpConfig::from_legacy(seed, get("TOTP Settings").unwrap_or("30;6")) {
            return Some(c);
        }
    }
    let (secret, algorithm) = if let Some(seed) = get("TimeOtp-Secret-Base32") {
        (decode_base32(seed)?, get("TimeOtp-Algorithm").unwrap_or("SHA1").to_string())
    } else if let Some(seed) = get("TimeOtp-Secret-Hex") {
        (hex::decode(seed.chars().filter(|c| !c.is_whitespace()).collect::<String>()).ok()?, get("TimeOtp-Algorithm").unwrap_or("SHA1").to_string())
    } else if let Some(seed) = get("TimeOtp-Secret-Base64") {
        use base64::{engine::general_purpose::STANDARD, Engine as _};
        let clean: String = seed.chars().filter(|c| !c.is_whitespace()).collect();
        (STANDARD.decode(clean.as_bytes()).ok()?, get("TimeOtp-Algorithm").unwrap_or("SHA1").to_string())
    } else {
        return None;
    };
    Some(OtpConfig {
        secret,
        digits: get("TimeOtp-Length").and_then(|v| v.parse().ok()).unwrap_or(6),
        period: get("TimeOtp-Period").and_then(|v| v.parse().ok()).unwrap_or(30),
        algorithm,
        steam: get("TimeOtp-Algorithm")
            .map(|a| canonical_algorithm(a) == "steam")
            .unwrap_or(false),
    })
}

fn encode_base32(input: &[u8]) -> String {
    const ALPHABET: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
    let mut bits = String::new();
    for byte in input {
        bits.push_str(&format!("{:08b}", byte));
    }
    while bits.len() % 5 != 0 {
        bits.push('0');
    }
    let mut out = String::new();
    for chunk in bits.as_bytes().chunks(5) {
        let index = u8::from_str_radix(std::str::from_utf8(chunk).unwrap(), 2).unwrap();
        out.push(ALPHABET[index as usize] as char);
    }
    out
}

#[allow(dead_code)]
pub fn otpauth_uri(config: &OtpConfig, label: &str, issuer: &str) -> String {
    let secret = encode_base32(&config.secret);
    format!(
        "otpauth://totp/{}?secret={}&digits={}&period={}&issuer={}",
        url::form_urlencoded::byte_serialize(label.as_bytes()).collect::<String>(),
        secret,
        config.digits,
        config.period,
        issuer
    )
}
