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
        let issuer = url
            .query_pairs()
            .find(|(k, _)| k == "issuer")
            .map(|(_, v)| v.into_owned())
            .unwrap_or_default();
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
    let clean: String = input
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .flat_map(|c| c.to_uppercase())
        .filter(|c| *c != '1' && *c != '0')
        .collect();
    let mut bits = String::new();
    for c in clean.chars() {
        let v = match c {
            'A'..='Z' => c as u8 - b'A',
            '2'..='7' => c as u8 - b'2' + 26,
            _ => return None,
        };
        bits.push_str(&format!("{:05b}", v));
    }
    let mut out = Vec::new();
    for chunk in bits.as_bytes().chunks(8) {
        if chunk.len() < 8 { break; }
        let byte = u8::from_str_radix(std::str::from_utf8(chunk).ok()?, 2).ok()?;
        out.push(byte);
    }
    Some(out)
}

fn hmac(algorithm: &str, key: &[u8], counter: u64) -> Vec<u8> {
    let msg = counter.to_be_bytes();
    if algorithm.eq_ignore_ascii_case("sha256") {
        let mut mac = Hmac::<Sha256>::new_from_slice(key).expect("hmac key");
        mac.update(&msg);
        mac.finalize().into_bytes().to_vec()
    } else if algorithm.eq_ignore_ascii_case("sha512") {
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
    if let (Some(seed), Some(settings)) = (get("TOTP Seed"), get("TOTP Settings")) {
        if let Some(c) = OtpConfig::from_legacy(seed, settings) {
            return Some(c);
        }
    }
    if let (Some(seed), Some(length), Some(period)) = (
        get("TimeOtp-Secret-Base32"),
        get("TimeOtp-Length"),
        get("TimeOtp-Period"),
    ) {
        let secret = decode_base32(seed)?;
        let algorithm = get("TimeOtp-Algorithm").unwrap_or("SHA1");
        return Some(OtpConfig {
            secret,
            digits: length.parse().unwrap_or(6),
            period: period.parse().unwrap_or(30),
            algorithm: algorithm.to_string(),
            steam: false,
        });
    }
    None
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
