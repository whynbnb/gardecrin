use std::path::Path;

use base64::{engine::general_purpose::STANDARD as B64, Engine as _};
use quick_xml::events::Event;
use quick_xml::Reader;

/// Convert a key file into the 32/64 byte component used by KeePass.
pub fn read_keyfile(path: &Path) -> Result<Vec<u8>, String> {
    let bytes = std::fs::read(path).map_err(|e| format!("read key file: {e}"))?;
    parse_keyfile(&bytes)
}

pub fn parse_keyfile(bytes: &[u8]) -> Result<Vec<u8>, String> {
    if let Some(xml_key) = parse_xml_keyfile(bytes)? {
        return Ok(xml_key);
    }
    if bytes.len() == 32 {
        return Ok(bytes.to_vec());
    }
    if bytes.len() == 64 {
        let text = String::from_utf8_lossy(bytes).trim().to_string();
        if let Ok(decoded) = hex::decode(&text) {
            if decoded.len() == 32 {
                return Ok(decoded);
            }
        }
    }
    Ok(crate::core::crypto::sha256(&[bytes]).to_vec())
}

fn parse_xml_keyfile(bytes: &[u8]) -> Result<Option<Vec<u8>>, String> {
    let text = String::from_utf8_lossy(bytes);
    if !text.contains("<KeyFile") {
        return Ok(None);
    }
    let mut reader = Reader::from_str(&text);
    reader.config_mut().trim_text(true);
    let mut stack: Vec<String> = Vec::new();
    let mut version = String::new();
    let mut data = String::new();
    loop {
        match reader.read_event() {
            Ok(Event::Start(e)) => stack.push(String::from_utf8_lossy(e.name().as_ref()).into_owned()),
            Ok(Event::Empty(e)) => stack.push(String::from_utf8_lossy(e.name().as_ref()).into_owned()),
            Ok(Event::End(_)) => {
                stack.pop();
            }
            Ok(Event::Text(e)) => {
                let value = e.unescape().map_err(|e| e.to_string())?.into_owned();
                if stack.last().map(String::as_str) == Some("Version") {
                    version = value;
                } else if stack.last().map(String::as_str) == Some("Data") {
                    data = value;
                }
            }
            Ok(Event::Eof) => break,
            Err(e) => return Err(format!("parse key file: {e}")),
            _ => {}
        }
    }
    if data.is_empty() {
        return Err("key file has no Data element".into());
    }
    let compact: String = data.chars().filter(|c| !c.is_whitespace()).collect();
    if version.starts_with("2") {
        if let Ok(v) = hex::decode(&compact) {
            return Ok(Some(v));
        }
    }
    if let Ok(v) = B64.decode(compact.as_bytes()) {
        return Ok(Some(v));
    }
    Ok(Some(compact.into_bytes()))
}

/// Generate a KeePass-compatible XML v2 key file.
pub fn generate_keyfile_xml() -> String {
    let key = crate::core::crypto::random_bytes(32);
    let hash = crate::core::crypto::sha256(&[&key]);
    format!(
        "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<KeyFile>\n  <Meta>\n    <Version>2.0</Version>\n  </Meta>\n  <Key>\n    <Data Hash=\"{}\">{}</Data>\n  </Key>\n</KeyFile>\n",
        hex::encode(hash),
        hex::encode(key)
    )
}
