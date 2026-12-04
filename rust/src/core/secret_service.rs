//! FreeDesktop.org Secret Service integration via the `secret-tool` CLI.
//!
//! On Linux desktops, `secret-tool` talks to the running Secret Service
//! (GNOME Keyring / KWallet). This module lets the user export selected
//! database entries to the keyring under a Gardecrin service label, and
//! remove them again. This is a client-side sync rather than acting as a
//! full D-Bus Secret Service provider.

use std::process::Command;

fn tool_available() -> bool {
    Command::new("secret-tool").arg("--help").output().map(|o| o.status.success()).unwrap_or(false)
}

#[derive(Clone, Debug)]
pub struct SyncResult {
    pub exported: usize,
    pub failed: usize,
    pub message: String,
}

/// Export a set of (account, password) pairs to the Secret Service.
pub fn export_secrets(entries: &[(String, String, String)]) -> Result<SyncResult, String> {
    if !tool_available() {
        return Err("secret-tool is not available (install libsecret-tools on Linux)".into());
    }
    let mut exported = 0;
    let mut failed = 0;
    for (account, title, password) in entries {
        let status = Command::new("secret-tool")
            .args(["store", "--label", title, "service", "dev.gardecrin", "account", account])
            .stdin(std::process::Stdio::piped())
            .spawn()
            .and_then(|mut child| {
                use std::io::Write;
                if let Some(stdin) = child.stdin.as_mut() {
                    stdin.write_all(password.as_bytes())?;
                }
                child.wait()
            });
        match status {
            Ok(s) if s.success() => exported += 1,
            _ => failed += 1,
        }
    }
    Ok(SyncResult {
        exported,
        failed,
        message: format!("exported {exported}, failed {failed}"),
    })
}

/// Remove Gardecrin secrets for the given accounts from the Secret Service.
pub fn clear_secrets(accounts: &[String]) -> Result<usize, String> {
    if !tool_available() {
        return Err("secret-tool is not available".into());
    }
    let mut removed = 0;
    for account in accounts {
        let status = Command::new("secret-tool")
            .args(["clear", "service", "dev.gardecrin", "account", account])
            .status();
        if status.map(|s| s.success()).unwrap_or(false) {
            removed += 1;
        }
    }
    Ok(removed)
}

/// Look up a secret by account from the Secret Service.
pub fn lookup_secret(account: &str) -> Result<Option<String>, String> {
    if !tool_available() {
        return Err("secret-tool is not available".into());
    }
    let output = Command::new("secret-tool")
        .args(["lookup", "service", "dev.gardecrin", "account", account])
        .output()
        .map_err(|e| e.to_string())?;
    if !output.status.success() {
        return Ok(None);
    }
    Ok(Some(String::from_utf8_lossy(&output.stdout).trim_end().to_string()))
}

/// Remove all Gardecrin secrets from the Secret Service.
pub fn clear_all() -> Result<usize, String> {
    if !tool_available() { return Err("secret-tool is not available".into()); }
    let output = Command::new("secret-tool")
        .args(["clear", "service", "dev.gardecrin"])
        .output()
        .map_err(|e| e.to_string())?;
    Ok(if output.status.success() { 1 } else { 0 })
}

pub fn available() -> bool {
    tool_available()
}
