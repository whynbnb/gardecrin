//! Minimal SSH agent client (RFC 4253 + OpenSSH agent protocol).
//!
//! Supports adding identities parsed from OpenSSH private keys stored as
//! entry attachments, listing loaded identities, and removing them. Uses the
//! `SSH_AUTH_SOCK` Unix socket on macOS/Linux and a named pipe on Windows.

use std::io::{Read, Write};

use ssh_key::private::KeypairData;
use ssh_key::PrivateKey;
use ssh_encoding::Encode;

fn put_string(out: &mut Vec<u8>, value: &[u8]) {
    out.extend_from_slice(&(value.len() as u32).to_be_bytes());
    out.extend_from_slice(value);
}

fn str_from<'a>(buf: &'a [u8], pos: &mut usize) -> Option<&'a [u8]> {
    if *pos + 4 > buf.len() { return None; }
    let len = u32::from_be_bytes(buf[*pos..*pos + 4].try_into().ok()?) as usize;
    *pos += 4;
    if *pos + len > buf.len() { return None; }
    let out = &buf[*pos..*pos + len];
    *pos += len;
    Some(out)
}

#[cfg(unix)]
fn connect(socket: &str) -> Result<std::os::unix::net::UnixStream, String> {
    std::os::unix::net::UnixStream::connect(socket).map_err(|e| format!("connect ssh-agent: {e}"))
}

#[cfg(windows)]
fn connect(socket: &str) -> Result<std::fs::File, String> {
    // Named pipes on Windows are ordinary file handles and implement
    // Read/Write directly (OwnedHandle does not).
    let path = if socket.starts_with(r"\\.\pipe\") {
        socket.to_string()
    } else {
        format!(r"\\.\pipe\{}", socket)
    };
    std::fs::OpenOptions::new()
        .read(true)
        .write(true)
        .open(std::path::Path::new(&path))
        .map_err(|e| format!("connect ssh-agent pipe: {e}"))
}

#[cfg(not(windows))]
fn agent_socket() -> Option<String> {
    std::env::var("SSH_AUTH_SOCK").ok().filter(|s| !s.is_empty())
}

#[cfg(windows)]
fn agent_socket() -> Option<String> {
    // The Windows OpenSSH agent listens on a named pipe; SSH_AUTH_SOCK is
    // often unset, so fall back to the standard pipe name.
    Some(
        std::env::var("SSH_AUTH_SOCK")
            .ok()
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| r"\\.\pipe\openssh-ssh-agent".to_string()),
    )
}

/// Send a request to the agent and read the reply.
#[cfg(unix)]
fn request(payload: &[u8]) -> Result<Vec<u8>, String> {
    let socket = agent_socket().ok_or("SSH_AUTH_SOCK not set")?;
    let mut stream = connect(&socket)?;
    let len = payload.len() as u32;
    stream.write_all(&len.to_be_bytes()).map_err(|e| e.to_string())?;
    stream.write_all(payload).map_err(|e| e.to_string())?;
    stream.flush().map_err(|e| e.to_string())?;
    let mut header = [0u8; 4];
    stream.read_exact(&mut header).map_err(|e| e.to_string())?;
    let reply_len = u32::from_be_bytes(header) as usize;
    if reply_len > 16 * 1024 * 1024 { return Err("agent reply too large".into()); }
    let mut reply = vec![0u8; reply_len];
    stream.read_exact(&mut reply).map_err(|e| e.to_string())?;
    Ok(reply)
}

#[cfg(windows)]
fn request(payload: &[u8]) -> Result<Vec<u8>, String> {
    // Windows OpenSSH agent uses a named pipe but with a different framing;
    // use a pipe client if available, else report unsupported.
    let socket = agent_socket().ok_or("SSH_AUTH_SOCK not set")?;
    let mut stream = connect(&socket)?;
    // std::fs::File implements Read/Write.
    let len = payload.len() as u32;
    stream.write_all(&len.to_be_bytes()).map_err(|e| e.to_string())?;
    stream.write_all(payload).map_err(|e| e.to_string())?;
    let mut header = [0u8; 4];
    stream.read_exact(&mut header).map_err(|e| e.to_string())?;
    let mut reply = vec![0u8; u32::from_be_bytes(header) as usize];
    stream.read_exact(&mut reply).map_err(|e| e.to_string())?;
    Ok(reply)
}

/// Whether an SSH agent appears reachable.
pub fn available() -> bool {
    if agent_socket().is_none() { return false; }
    request(&[0x0B]).is_ok()
}

/// List identity comments currently loaded in the agent.
pub fn list_identities() -> Result<Vec<String>, String> {
    let reply = request(&[0x0B])?;
    if reply.first() != Some(&0x0C) {
        return Err("agent refused identity list".into());
    }
    let count = u32::from_be_bytes(reply.get(1..5).ok_or("bad reply")?.try_into().unwrap()) as usize;
    let mut pos = 5;
    let mut out = Vec::new();
    for _ in 0..count {
        let key = str_from(&reply, &mut pos).ok_or("bad key blob")?;
        let comment = str_from(&reply, &mut pos).ok_or("bad comment")?;
        let _ = key;
        out.push(String::from_utf8_lossy(comment).into_owned());
    }
    Ok(out)
}

/// Add one OpenSSH private key (PEM bytes) to the agent with a comment.
pub fn add_identity(key_bytes: &[u8], comment: &str) -> Result<(), String> {
    let key = PrivateKey::from_openssh(key_bytes).map_err(|e| format!("parse ssh key: {e}"))?;
    if matches!(key.key_data(), KeypairData::Encrypted(_)) {
        return Err("encrypted SSH private keys are not supported".into());
    }
    let mut payload = vec![0x12u8]; // SSH_AGENTC_ADD_IDENTITY
    // KeypairData Encode emits algorithm string + algorithm-specific fields,
    // which is exactly the identity body expected by the agent.
    let mut encoded = Vec::new();
    key.key_data().encode(&mut encoded).map_err(|e| format!("encode ssh key: {e}"))?;
    payload.extend_from_slice(&encoded);
    put_string(&mut payload, comment.as_bytes());
    let reply = request(&payload)?;
    if reply.first() != Some(&0x06) {
        return Err("agent refused identity".into());
    }
    Ok(())
}

/// Remove the identity matching the given public key blob (openssh format).
pub fn remove_identity(public_blob: &[u8]) -> Result<(), String> {
    let mut payload = vec![0x11u8]; // SSH_AGENTC_REMOVE_IDENTITY
    put_string(&mut payload, public_blob);
    let reply = request(&payload)?;
    if reply.first() != Some(&0x06) {
        return Err("agent refused removal".into());
    }
    Ok(())
}

/// Fingerprint/public key of an attachment for display and removal.
pub fn identity_info(key_bytes: &[u8]) -> Result<(String, String), String> {
    let key = PrivateKey::from_openssh(key_bytes).map_err(|e| format!("parse ssh key: {e}"))?;
    let public = key.public_key();
    let blob = public.to_bytes().map_err(|e| e.to_string())?;
    Ok((public.fingerprint(ssh_key::HashAlg::Sha256).to_string(), hex::encode(&blob)))
}

/// Detect whether a file name/bytes look like an OpenSSH private key.
pub fn looks_like_private_key(name: &str, bytes: &[u8]) -> bool {
    let lower = name.to_ascii_lowercase();
    lower.contains("id_rsa") || lower.contains("id_ed25519") || lower.contains("id_ecdsa")
        || lower.ends_with(".pem") || lower.ends_with(".key")
        || bytes.windows(30).any(|w| w == b"-----BEGIN OPENSSH PRIVATE KEY-----")
}
