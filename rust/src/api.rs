use std::path::Path;
use std::sync::MutexGuard;

use crate::core::crypto::{self, OuterCipher};
use crate::core::format;
use crate::core::generator;
use crate::core::keyfile;
use crate::core::model::*;
use crate::core::totp;
use crate::core::vault::{self, Vault, VaultManager};

#[derive(Clone, Debug)]
pub struct OpenRequest {
    pub path: String,
    pub password: String,
    pub keyfile_path: Option<String>,
}

#[derive(Clone, Debug)]
pub struct CreateRequest {
    pub path: String,
    pub password: String,
    pub keyfile_path: Option<String>,
    pub name: String,
    pub kdf: String,
    pub cipher: String,
    pub memory_mb: u64,
    pub iterations: u64,
}

#[derive(Clone, Debug)]
pub struct VaultInfo {
    pub id: String,
    pub name: String,
    pub path: String,
    pub version: String,
    pub cipher: String,
    pub kdf: String,
    pub entry_count: i32,
    pub dirty: bool,
}

#[derive(Clone, Debug)]
pub struct GroupNode {
    pub uuid: String,
    pub name: String,
    pub icon_id: i32,
    pub depth: i32,
    pub entry_count: i32,
}

#[derive(Clone, Debug)]
pub struct EntryRow {
    pub uuid: String,
    pub group_uuid: String,
    pub group_path: String,
    pub title: String,
    pub username: String,
    pub url: String,
    pub tags: String,
    pub icon_id: i32,
    pub has_totp: bool,
    pub expired: bool,
}

#[derive(Clone, Debug)]
pub struct FieldDto {
    pub key: String,
    pub value: String,
    pub protected: bool,
}

#[derive(Clone, Debug)]
pub struct AttachmentDto {
    pub name: String,
    pub size: i32,
    pub has_data: bool,
}

#[derive(Clone, Debug)]
pub struct EntryDetail {
    pub uuid: String,
    pub group_uuid: String,
    pub icon_id: i32,
    pub tags: String,
    pub fields: Vec<FieldDto>,
    pub attachments: Vec<AttachmentDto>,
    pub created: String,
    pub modified: String,
    pub history_count: i32,
    pub has_totp: bool,
    pub expires: bool,
    pub expiry: String,
    pub custom_icon_uuid: String,
}

#[derive(Clone, Debug)]
pub struct TotpDto {
    pub code: String,
    pub seconds_left: i32,
}

#[derive(Clone, Debug)]
pub struct MetaInfo {
    pub name: String,
    pub description: String,
    pub default_user_name: String,
    pub generator: String,
    pub recycle_bin_enabled: bool,
    pub recycle_bin_uuid: String,
    pub history_max_items: i32,
    pub history_max_size: i64,
}

#[derive(Clone, Debug)]
pub struct StrengthDto {
    pub score: i32,
    pub label: String,
}

#[derive(Clone, Debug)]
pub struct HealthIssue {
    pub uuid: String,
    pub title: String,
    pub kind: String,
    pub detail: String,
}

#[derive(Clone, Debug)]
pub struct HealthReport {
    pub total_entries: i32,
    pub weak: i32,
    pub reused: i32,
    pub expired: i32,
    pub empty: i32,
    pub no_username: i32,
    pub common: i32,
    pub issues: Vec<HealthIssue>,
}

#[derive(Clone, Debug)]
pub struct CustomIconDto {
    pub uuid: String,
    pub data_b64: String,
}

#[derive(Clone, Debug)]
pub struct SshKeyInfo {
    pub entry_uuid: String,
    pub entry_title: String,
    pub attachment: String,
    pub fingerprint: String,
    pub public_blob: String,
}

#[derive(Clone, Debug)]
pub struct YubiKeyInfo {
    pub path: String,
    pub product: String,
    pub serial: String,
}

#[derive(Clone, Debug)]
pub struct SecretSyncResult {
    pub exported: i32,
    pub failed: i32,
    pub message: String,
}

#[derive(Clone, Debug)]
pub struct GeneratorRequest {
    pub length: i32,
    pub lower: bool,
    pub upper: bool,
    pub digits: bool,
    pub symbols: bool,
    pub ambiguous: bool,
    pub words: i32,
    pub separator: String,
    pub capitalization: String,
}

impl From<GeneratorRequest> for generator::GeneratorSpec {
    fn from(value: GeneratorRequest) -> Self {
        Self {
            length: value.length.max(4) as usize,
            lower: value.lower,
            upper: value.upper,
            digits: value.digits,
            symbols: value.symbols,
            ambiguous: value.ambiguous,
            words: value.words.max(2) as usize,
            separator: value.separator,
            capitalization: value.capitalization,
        }
    }
}

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

#[flutter_rust_bridge::frb(sync)]
pub fn supported_kdfs() -> Vec<String> {
    vec!["Argon2id".into(), "Argon2d".into(), "AES-KDF".into()]
}

#[flutter_rust_bridge::frb(sync)]
pub fn supported_ciphers() -> Vec<String> {
    vec!["AES-256-CBC".into(), "ChaCha20".into(), "Twofish-256-CBC".into()]
}

fn info(vault: &Vault) -> VaultInfo {
    VaultInfo {
        id: vault.id.clone(),
        name: vault.database.meta.database_name.clone(),
        path: vault.path.to_string_lossy().into_owned(),
        version: format!("{}.{}", vault.database.version_major, vault.database.version_minor),
        cipher: vault.database.cipher.name().into(),
        kdf: vault.database.kdf.name().into(),
        entry_count: vault.database.root.entry_count() as i32,
        dirty: vault.dirty,
    }
}

pub fn open_database(req: OpenRequest) -> Result<VaultInfo, String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let keyfile = req.keyfile_path.as_deref().map(Path::new);
    let id = guard.open(Path::new(&req.path), &req.password, keyfile)?;
    Ok(info(guard.get(&id)?))
}

pub fn create_database(req: CreateRequest) -> Result<VaultInfo, String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let cipher = match req.cipher.as_str() {
        "ChaCha20" => "chacha20",
        "Twofish-256-CBC" => "twofish",
        _ => "aes",
    };
    let kdf = match req.kdf.as_str() {
        "AES-KDF" => "aes",
        "Argon2d" => "argon2d",
        _ => "argon2id",
    };
    let id = guard.create(
        Path::new(&req.path),
        &req.password,
        req.keyfile_path.as_deref().map(Path::new),
        &req.name,
        kdf,
        cipher,
        req.memory_mb,
        req.iterations,
    )?;
    Ok(info(guard.get(&id)?))
}

#[flutter_rust_bridge::frb(sync)]
pub fn list_databases() -> Vec<VaultInfo> {
    let guard = match vault::manager().lock() {
        Ok(g) => g,
        Err(_) => return Vec::new(),
    };
    guard.values().map(info).collect()
}

#[flutter_rust_bridge::frb(sync)]
pub fn close_database(id: String) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    guard.remove(&id).ok_or_else(|| "session not found".to_string())?;
    Ok(())
}

/// Whether the open session has unsaved modifications.
#[flutter_rust_bridge::frb(sync)]
pub fn database_dirty(id: String) -> Result<bool, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    Ok(guard.get(&id)?.dirty)
}

#[flutter_rust_bridge::frb(sync)]
pub fn close_all_databases() {
    if let Ok(mut guard) = vault::manager().lock() {
        guard.clear_all();
    }
}

pub fn save_database(id: String, path: Option<String>) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    guard.save(&id, path.as_deref().map(Path::new))
}

pub fn change_password(id: String, password: String, keyfile_path: Option<String>) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    guard.change_password(&id, &password, keyfile_path.as_deref().map(Path::new))
}

#[flutter_rust_bridge::frb(sync)]
pub fn list_groups(id: String) -> Result<Vec<GroupNode>, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    Ok(vault::collect_groups(&vault.database)
        .into_iter()
        .map(|(uuid, name, depth, count)| GroupNode {
            uuid,
            name,
            icon_id: 48,
            depth: depth as i32,
            entry_count: count as i32,
        })
        .collect())
}

#[flutter_rust_bridge::frb(sync)]
pub fn list_entries(id: String, group_uuid: Option<String>, query: String) -> Result<Vec<EntryRow>, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    let filter = group_uuid.as_deref().and_then(vault::parse_uuid);
    let mut rows: Vec<EntryRow> = vault::find_entries(&vault.database, filter.as_ref(), &query)
        .into_iter()
        .map(|(group, entry)| {
            let fields: Vec<(String, String)> = entry
                .fields
                .iter()
                .map(|(k, v)| (k.clone(), v.text.clone()))
                .collect();
            EntryRow {
                uuid: vault::uuid_string(&entry.uuid),
                group_uuid: vault::uuid_string(&group.uuid),
                group_path: vault::group_path(&vault.database, &group.uuid),
                title: resolve_refs(&vault.database, entry, entry.title()),
                username: resolve_refs(&vault.database, entry, entry.username()),
                url: resolve_refs(&vault.database, entry, entry.get("URL")),
                tags: entry.tags.clone(),
                icon_id: entry.icon_id as i32,
                has_totp: totp::config_for_fields(&fields).is_some(),
                expired: is_expired(&entry.times),
            }
        })
        .collect();
    rows.sort_by(|a, b| a.title.to_lowercase().cmp(&b.title.to_lowercase()));
    Ok(rows)
}

/// Whether `target` is the recycle bin group or any group inside its subtree.
fn in_recycle_bin(db: &Database, target: &[u8; 16]) -> bool {
    let Some(bin_uuid) = db.recycle_bin_uuid() else { return false; };
    let Some(bin) = db.root.find_group(&bin_uuid) else { return false; };
    bin.find_group(target).is_some()
}

fn mark_deleted(db: &mut Database, uuid: [u8; 16], time: &str) {
    if let Some(existing) = db.deleted_objects.iter_mut().find(|(u, _)| *u == uuid) {
        if time > existing.1.as_str() {
            existing.1 = time.to_string();
        }
    } else {
        db.deleted_objects.push((uuid, time.to_string()));
    }
}

fn is_expired(times: &Times) -> bool {
    if times.expires != "True" || times.expiry.is_empty() {
        return false;
    }
    chrono::DateTime::parse_from_rfc3339(&times.expiry)
        .map(|dt| dt < chrono::Utc::now())
        .unwrap_or(false)
}

fn field_code(key: &str) -> &str {
    match key {
        "U" => "UserName",
        "P" => "Password",
        "T" => "Title",
        "A" | "URL" => "URL",
        "N" => "Notes",
        other => other,
    }
}

fn entry_field(entry: &Entry, key: &str) -> String {
    if key.eq_ignore_ascii_case("I") {
        return vault::uuid_string(&entry.uuid);
    }
    entry.get(field_code(key)).to_string()
}

fn resolve_refs(db: &Database, current: &Entry, value: &str) -> String {
    if !value.contains("{REF:") {
        return value.to_string();
    }
    fn find_target<'a>(group: &'a Group, search_in: &str, needle: &str) -> Option<&'a Entry> {
        let mut partial: Option<&'a Entry> = None;
        fn walk<'a>(group: &'a Group, search_in: &str, needle: &str, partial: &mut Option<&'a Entry>) -> Option<&'a Entry> {
            for e in &group.entries {
                let matched = if search_in.eq_ignore_ascii_case("I") {
                    vault::parse_uuid(needle).map(|u| u == e.uuid).unwrap_or(false)
                        || vault::uuid_string(&e.uuid).eq_ignore_ascii_case(needle)
                } else {
                    let hay = entry_field(e, search_in);
                    if hay.eq_ignore_ascii_case(needle) {
                        return Some(e);
                    }
                    if partial.is_none() && hay.to_lowercase().contains(&needle.to_lowercase()) {
                        *partial = Some(e);
                    }
                    false
                };
                if matched {
                    return Some(e);
                }
            }
            for g in &group.groups {
                if let Some(found) = walk(g, search_in, needle, partial) {
                    return Some(found);
                }
            }
            None
        }
        walk(group, search_in, needle, &mut partial).or(partial)
    }

    let mut out = value.to_string();
    // Repeated replacement handles references nested inside referenced fields.
    for _ in 0..16 {
        let start = match out.find("{REF:") { Some(i) => i, None => break };
        let end = match out[start..].find('}') { Some(i) => start + i, None => break };
        let spec = &out[start + 5..end];
        let parts: Vec<&str> = spec.split(':').collect();
        let replacement = match parts.len() {
            1 => entry_field(current, parts[0]),
            2 => {
                let (wanted, search_in) = match parts[0].split_once('@') {
                    Some((wanted, search_in)) => (wanted, search_in),
                    None => (parts[0], "I"),
                };
                find_target(&db.root, search_in, parts[1])
                    .map(|e| entry_field(e, wanted))
                    .unwrap_or_default()
            }
            3 => find_target(&db.root, parts[1], parts[2])
                .map(|e| entry_field(e, parts[0]))
                .unwrap_or_default(),
            _ => String::new(),
        };
        out.replace_range(start..=end, &replacement);
    }
    out
}

fn entry_detail(db: &Database, group_uuid: &[u8; 16], entry: &Entry) -> EntryDetail {
    let fields: Vec<(String, String)> = entry
        .fields
        .iter()
        .map(|(k, v)| (k.clone(), v.text.clone()))
        .collect();
    EntryDetail {
        uuid: vault::uuid_string(&entry.uuid),
        group_uuid: vault::uuid_string(group_uuid),
        icon_id: entry.icon_id as i32,
        tags: entry.tags.clone(),
        fields: entry
            .fields
            .iter()
            .map(|(k, v)| FieldDto {
                key: k.clone(),
                value: resolve_refs(db, entry, &v.text),
                protected: v.protected,
            })
            .collect(),
        attachments: entry
            .attachments
            .iter()
            .map(|a| AttachmentDto {
                name: a.name.clone(),
                size: a.data.len() as i32,
                has_data: !a.data.is_empty() || a.reference != usize::MAX,
            })
            .collect(),
        created: entry.times.created.clone(),
        modified: entry.times.modified.clone(),
        history_count: entry.history.len() as i32,
        has_totp: totp::config_for_fields(&fields).is_some(),
        expires: entry.times.expires.eq_ignore_ascii_case("true"),
        expiry: entry.times.expiry.clone(),
        custom_icon_uuid: entry.custom_icon_uuid.map(|u| vault::uuid_string(&u)).unwrap_or_default(),
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn get_entry(id: String, uuid: String) -> Result<EntryDetail, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    let target = vault::parse_uuid(&uuid).ok_or("invalid entry uuid")?;
    fn find<'a>(group: &'a Group, target: &[u8; 16]) -> Option<(&'a Group, &'a Entry)> {
        for e in &group.entries {
            if &e.uuid == target { return Some((group, e)); }
        }
        for g in &group.groups {
            if let Some(found) = find(g, target) { return Some(found); }
        }
        None
    }
    let (group, entry) = find(&vault.database.root, &target).ok_or("entry not found")?;
    Ok(entry_detail(&vault.database, &group.uuid, entry))
}

fn apply_detail(entry: &mut Entry, detail: &EntryDetail) {
    let old_fields = std::mem::take(&mut entry.fields);
    for field in &detail.fields {
        let protected = old_fields
            .iter()
            .find(|(k, _)| k == &field.key)
            .map(|(_, v)| v.protected)
            .unwrap_or(field.protected);
        entry.fields.push((field.key.clone(), Value { text: field.value.clone(), protected }));
    }
    entry.icon_id = detail.icon_id as u32;
    entry.tags = detail.tags.clone();
    entry.times.expires = if detail.expires { "True".into() } else { "False".into() };
    entry.times.expiry = detail.expiry.clone();
    entry.custom_icon_uuid = vault::parse_uuid(&detail.custom_icon_uuid);
    entry.times.touch();
}

pub fn create_entry(id: String, group_uuid: String, detail: EntryDetail) -> Result<String, String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let uuid = {
        let vault = guard.get_mut(&id)?;
        let target = vault::parse_uuid(&group_uuid).ok_or("invalid group uuid")?;
        if in_recycle_bin(&vault.database, &target) {
            return Err("cannot create entries inside the recycle bin".into());
        }
        let group = vault.database.root.find_group_mut(&target).ok_or("group not found")?;
        let mut entry = Entry::new();
        apply_detail(&mut entry, &detail);
        let uuid = vault::uuid_string(&entry.uuid);
        group.entries.push(entry);
        vault.dirty = true;
        uuid
    };
    Ok(uuid)
}

pub fn update_entry(id: String, detail: EntryDetail) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let target = vault::parse_uuid(&detail.uuid).ok_or("invalid entry uuid")?;
    let old = vault.database.root.find_entry_mut(&target).ok_or("entry not found")?.clone();
    let entry = vault.database.root.find_entry_mut(&target).unwrap();
    apply_detail(entry, &detail);
    let mut history = std::mem::take(&mut entry.history);
    history.push(old);
    let limit = vault.database.meta.history_max_items as usize;
    if history.len() > limit { history.drain(0..history.len() - limit); }
    entry.history = history;
    vault.dirty = true;
    Ok(())
}

pub fn delete_entry(id: String, uuid: String, recycle: bool) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let target = vault::parse_uuid(&uuid).ok_or("invalid entry uuid")?;
    let recycle = recycle && vault.database.meta.recycle_bin_enabled;
    let bin_uuid = if recycle {
        let bin_uuid = vault.database.recycle_bin_uuid().ok_or("recycle bin not enabled")?;
        if vault.database.root.find_group(&bin_uuid).is_none() {
            return Err("recycle bin group missing".into());
        }
        Some(bin_uuid)
    } else {
        None
    };
    let removed = vault.database.root.remove_entry(&target).ok_or("entry not found")?;
    let now = chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true);
    mark_deleted(&mut vault.database, target, &now);
    if let Some(bin_uuid) = bin_uuid {
        if let Some(bin) = vault.database.root.find_group_mut(&bin_uuid) {
            bin.entries.push(removed);
        }
    }
    vault.dirty = true;
    Ok(())
}

pub fn move_entry(id: String, uuid: String, group_uuid: String) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let target = vault::parse_uuid(&uuid).ok_or("invalid entry uuid")?;
    let destination = vault::parse_uuid(&group_uuid).ok_or("invalid group uuid")?;
    if in_recycle_bin(&vault.database, &destination) {
        return Err("use delete to move an entry into the recycle bin".into());
    }
    // Validate the destination before removing the entry; otherwise a bad
    // destination would silently drop the entry from the database.
    if vault.database.root.find_group(&destination).is_none() {
        return Err("group not found".into());
    }
    let mut entry = vault.database.root.remove_entry(&target).ok_or("entry not found")?;
    entry.times.touch();
    let group = vault.database.root.find_group_mut(&destination).ok_or("group not found")?;
    group.entries.push(entry);
    vault.dirty = true;
    Ok(())
}

#[flutter_rust_bridge::frb(sync)]
pub fn get_entry_history(id: String, uuid: String) -> Result<Vec<EntryDetail>, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    let target = vault::parse_uuid(&uuid).ok_or("invalid entry uuid")?;
    fn find<'a>(group: &'a Group, target: &[u8; 16]) -> Option<(&'a Group, &'a Entry)> {
        for e in &group.entries {
            if &e.uuid == target { return Some((group, e)); }
        }
        for g in &group.groups {
            if let Some(found) = find(g, target) { return Some(found); }
        }
        None
    }
    let (group, entry) = find(&vault.database.root, &target).ok_or("entry not found")?;
    Ok(entry
        .history
        .iter()
        .map(|h| entry_detail(&vault.database, &group.uuid, h))
        .collect())
}

pub fn restore_history(id: String, uuid: String, index: i32) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let target = vault::parse_uuid(&uuid).ok_or("invalid entry uuid")?;
    let entry = vault.database.root.find_entry_mut(&target).ok_or("entry not found")?;
    let index = index as usize;
    let snapshot = entry.history.get(index).cloned().ok_or("history entry not found")?;
    // Keep the pre-restore state as a new history entry so nothing is lost.
    let previous = entry.clone();
    *entry = snapshot;
    let limit = vault.database.meta.history_max_items as usize;
    let mut history = std::mem::take(&mut entry.history);
    history.push(previous);
    if history.len() > limit {
        history.drain(0..history.len() - limit);
    }
    entry.history = history;
    entry.times.touch();
    vault.dirty = true;
    Ok(())
}

pub fn create_group(id: String, parent_uuid: String, name: String) -> Result<String, String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let uuid = {
        let vault = guard.get_mut(&id)?;
        let target = vault::parse_uuid(&parent_uuid).ok_or("invalid group uuid")?;
        if in_recycle_bin(&vault.database, &target) {
            return Err("cannot create sub-groups inside the recycle bin".into());
        }
        let mut group = Group::new(name);
        group.icon_id = 48;
        let uuid = vault::uuid_string(&group.uuid);
        vault.database.root.find_group_mut(&target).ok_or("group not found")?.groups.push(group);
        vault.dirty = true;
        uuid
    };
    Ok(uuid)
}

pub fn rename_group(id: String, group_uuid: String, name: String) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let target = vault::parse_uuid(&group_uuid).ok_or("invalid group uuid")?;
    let group = vault.database.root.find_group_mut(&target).ok_or("group not found")?;
    group.name = name;
    group.times.touch();
    vault.dirty = true;
    Ok(())
}

pub fn delete_group(id: String, group_uuid: String) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let target = vault::parse_uuid(&group_uuid).ok_or("invalid group uuid")?;
    if vault.database.meta.recycle_bin_enabled && vault.database.recycle_bin_uuid() == Some(target) {
        return Err("cannot delete the recycle bin group".into());
    }
    let bin_uuid = if vault.database.meta.recycle_bin_enabled {
        let bin_uuid = vault.database.recycle_bin_uuid().ok_or("recycle bin not enabled")?;
        if vault.database.root.find_group(&bin_uuid).is_none() {
            return Err("recycle bin group missing".into());
        }
        Some(bin_uuid)
    } else {
        None
    };
    let removed = vault.database.root.remove_group(&target).ok_or("group not found")?;
    let now = chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true);
    // KeePass records every group, entry and nested group removed with a
    // deleted group so that merges/deletions propagate correctly.
    fn collect_deleted(group: &Group, now: &str, out: &mut Vec<([u8; 16], String)>) {
        out.push((group.uuid, now.to_string()));
        for entry in &group.entries {
            out.push((entry.uuid, now.to_string()));
        }
        for child in &group.groups {
            collect_deleted(child, now, out);
        }
    }
    let mut deleted = Vec::new();
    collect_deleted(&removed, &now, &mut deleted);
    for (uuid, time) in deleted {
        mark_deleted(&mut vault.database, uuid, &time);
    }
    if let Some(bin_uuid) = bin_uuid {
        if bin_uuid != target {
            if let Some(bin) = vault.database.root.find_group_mut(&bin_uuid) {
                bin.groups.push(removed);
            }
        }
    }
    vault.dirty = true;
    Ok(())
}

pub fn set_attachment(id: String, entry_uuid: String, name: String, data: Vec<u8>) -> Result<(), String> {
    if name.trim().is_empty() {
        return Err("attachment name cannot be empty".into());
    }
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let target = vault::parse_uuid(&entry_uuid).ok_or("invalid entry uuid")?;
    let is_kdbx4 = vault.database.is_kdbx4();
    let Database { root, attachments, .. } = &mut vault.database;
    let entry = root.find_entry_mut(&target).ok_or("entry not found")?;
    if let Some(existing) = entry.attachments.iter_mut().find(|a| a.name == name) {
        // Replace an attachment with the same name instead of creating a
        // duplicate key that could never be addressed by name again.
        if is_kdbx4 {
            if existing.reference != usize::MAX && existing.reference < attachments.len() {
                attachments[existing.reference] = data.clone();
            } else {
                existing.reference = attachments.len();
                attachments.push(data.clone());
            }
        } else {
            existing.reference = usize::MAX;
        }
        existing.data = data;
    } else {
        let reference = if is_kdbx4 {
            attachments.push(data.clone());
            attachments.len() - 1
        } else {
            usize::MAX
        };
        entry.attachments.push(Attachment { name, reference, data });
    }
    vault.dirty = true;
    Ok(())
}

pub fn get_attachment(id: String, entry_uuid: String, name: String) -> Result<Vec<u8>, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    let target = vault::parse_uuid(&entry_uuid).ok_or("invalid entry uuid")?;
    fn find<'a>(group: &'a Group, target: &[u8; 16]) -> Option<&'a Entry> {
        for e in &group.entries { if &e.uuid == target { return Some(e); } }
        for g in &group.groups { if let Some(f) = find(g, target) { return Some(f); } }
        None
    }
    let entry = find(&vault.database.root, &target).ok_or("entry not found")?;
    let att = entry.attachments.iter().find(|a| a.name == name).ok_or("attachment not found")?;
    if !att.data.is_empty() {
        return Ok(att.data.clone());
    }
    if att.reference != usize::MAX {
        if let Some(data) = vault.database.attachments.get(att.reference) {
            return Ok(data.clone());
        }
    }
    Ok(att.data.clone())
}

pub fn delete_attachment(id: String, entry_uuid: String, name: String) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let target = vault::parse_uuid(&entry_uuid).ok_or("invalid entry uuid")?;
    {
        let entry = vault.database.root.find_entry_mut(&target).ok_or("entry not found")?;
        let pos = entry.attachments.iter().position(|a| a.name == name).ok_or("attachment not found")?;
        entry.attachments.remove(pos);
    }
    // Drop binary data that is no longer referenced so deleted attachments
    // do not linger in the KDBX4 inner header.
    vault::compact_attachments(&mut vault.database);
    vault.dirty = true;
    Ok(())
}

#[flutter_rust_bridge::frb(sync)]
pub fn generate_password(req: GeneratorRequest) -> String {
    generator::password(&req.into())
}

#[flutter_rust_bridge::frb(sync)]
pub fn generate_passphrase(req: GeneratorRequest) -> String {
    generator::passphrase(&req.into())
}

#[flutter_rust_bridge::frb(sync)]
pub fn password_strength(text: String) -> StrengthDto {
    let (score, label) = generator::strength(&text);
    StrengthDto { score: score as i32, label }
}

#[flutter_rust_bridge::frb(sync)]
pub fn new_uuid() -> String {
    uuid::Uuid::new_v4().to_string()
}

#[flutter_rust_bridge::frb(sync)]
pub fn get_totp(id: String, uuid: String) -> Result<TotpDto, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    let target = vault::parse_uuid(&uuid).ok_or("invalid entry uuid")?;
    fn find<'a>(group: &'a Group, target: &[u8; 16]) -> Option<&'a Entry> {
        for e in &group.entries { if &e.uuid == target { return Some(e); } }
        for g in &group.groups { if let Some(f) = find(g, target) { return Some(f); } }
        None
    }
    let entry = find(&vault.database.root, &target).ok_or("entry not found")?;
    let fields: Vec<(String, String)> = entry.fields.iter().map(|(k, v)| (k.clone(), v.text.clone())).collect();
    let config = totp::config_for_fields(&fields).ok_or("no TOTP configuration found")?;
    let now = chrono::Utc::now().timestamp().max(0) as u64;
    Ok(TotpDto {
        code: totp::totp(&config, now),
        seconds_left: totp::remaining(&config, now) as i32,
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn get_meta(id: String) -> Result<MetaInfo, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    Ok(MetaInfo {
        name: vault.database.meta.database_name.clone(),
        description: vault.database.meta.database_description.clone(),
        default_user_name: vault.database.meta.default_user_name.clone(),
        generator: vault.database.meta.generator.clone(),
        recycle_bin_enabled: vault.database.meta.recycle_bin_enabled,
        recycle_bin_uuid: vault.database.recycle_bin_uuid().map(|u| vault::uuid_string(&u)).unwrap_or_default(),
        history_max_items: vault.database.meta.history_max_items as i32,
        history_max_size: vault.database.meta.history_max_size as i64,
    })
}

pub fn set_meta(
    id: String,
    name: String,
    description: String,
    default_user_name: String,
    recycle_bin_enabled: bool,
    history_max_items: i32,
) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    vault.database.meta.database_name = name;
    vault.database.meta.database_description = description;
    vault.database.meta.default_user_name = default_user_name;
    vault.database.meta.recycle_bin_enabled = recycle_bin_enabled;
    vault.database.meta.history_max_items = history_max_items.max(0) as u32;
    vault.dirty = true;
    Ok(())
}

/// List custom icons stored in the database metadata.
#[flutter_rust_bridge::frb(sync)]
pub fn list_custom_icons(id: String) -> Result<Vec<CustomIconDto>, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    Ok(vault.database.meta.custom_icons.iter().map(|icon| CustomIconDto {
        uuid: vault::uuid_string(&icon.uuid),
        data_b64: base64::Engine::encode(&base64::engine::general_purpose::STANDARD, &icon.data),
    }).collect())
}

/// Add a PNG icon to the database and return its UUID for use on entries.
pub fn add_custom_icon(id: String, data: Vec<u8>) -> Result<String, String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    if data.is_empty() { return Err("empty icon data".into()); }
    if data.len() > 1024 * 1024 { return Err("icon too large (max 1MB)".into()); }
    let uuid = *uuid::Uuid::new_v4().as_bytes();
    vault.database.meta.custom_icons.push(crate::core::model::CustomIcon { uuid, data });
    vault.dirty = true;
    Ok(vault::uuid_string(&uuid))
}

/// Set the standard icon id and/or custom icon uuid on an entry.
pub fn set_entry_icon(id: String, uuid: String, icon_id: Option<i32>, custom_icon_uuid: Option<String>) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let target = vault::parse_uuid(&uuid).ok_or("invalid entry uuid")?;
    let entry = vault.database.root.find_entry_mut(&target).ok_or("entry not found")?;
    if let Some(icon) = icon_id { entry.icon_id = icon.max(0) as u32; }
    entry.custom_icon_uuid = custom_icon_uuid.as_deref().and_then(vault::parse_uuid);
    vault.dirty = true;
    Ok(())
}

/// Whether an SSH agent is reachable via SSH_AUTH_SOCK.
#[flutter_rust_bridge::frb(sync)]
pub fn ssh_agent_available() -> bool {
    crate::core::ssh_agent::available()
}

/// Identities currently loaded in the SSH agent.
#[flutter_rust_bridge::frb(sync)]
pub fn ssh_agent_identities() -> Result<Vec<String>, String> {
    crate::core::ssh_agent::list_identities()
}

/// Scan the active database for SSH private keys stored as attachments.
#[flutter_rust_bridge::frb(sync)]
pub fn list_ssh_keys(id: String) -> Result<Vec<SshKeyInfo>, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    let mut out = Vec::new();
    for (_group, entry) in vault::find_entries(&vault.database, None, "") {
        for attachment in &entry.attachments {
            let data = if !attachment.data.is_empty() {
                attachment.data.clone()
            } else if attachment.reference != usize::MAX {
                vault.database.attachments.get(attachment.reference).cloned().unwrap_or_default()
            } else {
                Vec::new()
            };
            let bytes = data.as_slice();
            if !crate::core::ssh_agent::looks_like_private_key(&attachment.name, bytes) {
                continue;
            }
            if let Ok((fingerprint, blob)) = crate::core::ssh_agent::identity_info(bytes) {
                out.push(SshKeyInfo {
                    entry_uuid: vault::uuid_string(&entry.uuid),
                    entry_title: entry.title().to_string(),
                    attachment: attachment.name.clone(),
                    fingerprint,
                    public_blob: blob,
                });
            }
        }
    }
    Ok(out)
}

/// Load an SSH key attachment into the agent.
pub fn ssh_agent_add(id: String, entry_uuid: String, attachment: String) -> Result<(), String> {
    let bytes = {
        let guard = vault::manager().lock().map_err(|e| e.to_string())?;
        let vault = guard.get(&id)?;
        let target = vault::parse_uuid(&entry_uuid).ok_or("invalid entry uuid")?;
        fn find<'a>(group: &'a Group, target: &[u8; 16]) -> Option<&'a Entry> {
            for e in &group.entries { if &e.uuid == target { return Some(e); } }
            for g in &group.groups { if let Some(f) = find(g, target) { return Some(f); } }
            None
        }
        let entry = find(&vault.database.root, &target).ok_or("entry not found")?;
        let att = entry.attachments.iter().find(|a| a.name == attachment).ok_or("attachment not found")?;
        if !att.data.is_empty() {
            att.data.clone()
        } else if att.reference != usize::MAX {
            vault.database.attachments.get(att.reference).cloned().unwrap_or_default()
        } else {
            Vec::new()
        }
    };
    let comment = format!("Gardecrin: {entry_uuid}");
    crate::core::ssh_agent::add_identity(&bytes, &comment)
}

/// Remove an identity from the agent by its public key blob (hex).
pub fn ssh_agent_remove(public_blob_hex: String) -> Result<(), String> {
    let blob = hex::decode(&public_blob_hex).map_err(|e| format!("invalid public key blob: {e}"))?;
    crate::core::ssh_agent::remove_identity(&blob)
}

/// List connected YubiKeys.
#[flutter_rust_bridge::frb(sync)]
pub fn yubikey_list() -> Result<Vec<YubiKeyInfo>, String> {
    Ok(crate::core::yubikey::list_devices()?
        .into_iter()
        .map(|d| YubiKeyInfo { path: d.path, product: d.product, serial: d.serial })
        .collect())
}

/// Generate a random challenge (hex) for YubiKey enrollment.
#[flutter_rust_bridge::frb(sync)]
pub fn yubikey_new_challenge() -> String {
    hex::encode(crate::core::yubikey::new_challenge())
}

/// Perform HMAC-SHA1 challenge-response, returning the 32-byte derived key (hex).
#[flutter_rust_bridge::frb(sync)]
pub fn yubikey_challenge(slot: u8, challenge_hex: String) -> Result<String, String> {
    let challenge = hex::decode(&challenge_hex).map_err(|e| format!("invalid challenge: {e}"))?;
    let response = crate::core::yubikey::challenge_response(slot, &challenge)?;
    Ok(hex::encode(crate::core::yubikey::response_to_key(&response)))
}

/// Open a database using a YubiKey-derived key component.
pub fn yubikey_open_database(req: OpenRequest, key_hex: String) -> Result<VaultInfo, String> {
    let extra = hex::decode(&key_hex).map_err(|e| format!("invalid yubikey key: {e}"))?;
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let id = guard.open_with_extra(
        Path::new(&req.path),
        &req.password,
        req.keyfile_path.as_deref().map(Path::new),
        Some(&extra),
    )?;
    Ok(info(guard.get(&id)?))
}

/// Create a database using a YubiKey-derived key component.
pub fn yubikey_create_database(req: CreateRequest, key_hex: String) -> Result<VaultInfo, String> {
    let extra = hex::decode(&key_hex).map_err(|e| format!("invalid yubikey key: {e}"))?;
    let cipher = match req.cipher.as_str() {
        "ChaCha20" => "chacha20",
        "Twofish-256-CBC" => "twofish",
        _ => "aes",
    };
    let kdf = match req.kdf.as_str() {
        "AES-KDF" => "aes",
        "Argon2d" => "argon2d",
        _ => "argon2id",
    };
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let id = guard.create_with_extra(
        Path::new(&req.path),
        &req.password,
        req.keyfile_path.as_deref().map(Path::new),
        &req.name,
        kdf,
        cipher,
        req.memory_mb,
        req.iterations,
        Some(&extra),
    )?;
    Ok(info(guard.get(&id)?))
}

/// Configure the currently unlocked database so it additionally requires the
/// YubiKey HMAC-SHA1 response for the given slot/challenge. The challenge must
/// be reused for later unlocks (persist it with the vault record).
pub fn yubikey_enroll(id: String, slot: u8, challenge_hex: String) -> Result<(), String> {
    let challenge = hex::decode(&challenge_hex).map_err(|e| format!("invalid challenge: {e}"))?;
    let response = crate::core::yubikey::challenge_response(slot, &challenge)?;
    let key = crate::core::yubikey::response_to_key(&response);
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    {
        let vault = guard.get_mut(&id)?;
        if vault.database.meta.custom_data.iter().any(|(k, _)| k == "Gardecrin.YubiKey") {
            return Err("this database is already protected by a YubiKey".into());
        }
        if vault.extra_key.is_some() {
            return Err("this session already has an extra hardware key component".into());
        }
        vault.extra_key = Some(key.to_vec());
        vault.database.meta.custom_data.push((
            "Gardecrin.YubiKey".into(),
            format!("{}:{}", slot, challenge_hex.to_ascii_lowercase()),
        ));
        vault.dirty = true;
    }
    guard.save(&id, None)
}

/// Whether the Secret Service CLI (secret-tool) is available.
#[flutter_rust_bridge::frb(sync)]
pub fn secret_service_available() -> bool {
    crate::core::secret_service::available()
}

/// Export all entries with a non-empty password to the system Secret Service.
pub fn secret_service_export(id: String) -> Result<SecretSyncResult, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    let entries: Vec<(String, String, String)> = vault::find_entries(&vault.database, None, "")
        .into_iter()
        .map(|(_, e)| {
            (
                if e.username().is_empty() { vault::uuid_string(&e.uuid) } else { e.username().to_string() },
                e.title().to_string(),
                e.get("Password").to_string(),
            )
        })
        .filter(|(_, _, pw)| !pw.is_empty())
        .collect();
    let result = crate::core::secret_service::export_secrets(&entries)?;
    Ok(SecretSyncResult {
        exported: result.exported as i32,
        failed: result.failed as i32,
        message: result.message,
    })
}

/// Remove all Gardecrin secrets from the system Secret Service.
#[flutter_rust_bridge::frb(sync)]
pub fn secret_service_clear() -> Result<i32, String> {
    Ok(crate::core::secret_service::clear_all().map(|n| n as i32)?)
}

/// Export a single group (with its entries and subgroups) as a standalone KDBX.
pub fn export_group(id: String, group_uuid: String, path: String, password: String) -> Result<(), String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    let target = vault::parse_uuid(&group_uuid).ok_or("invalid group uuid")?;
    let group = vault.database.root.find_group(&target).ok_or("group not found")?;
    let mut db = Database::new(&group.name, vault.database.kdf.clone(), vault.database.cipher.clone());
    // A share file is protected by its own password only; never inherit the
    // source vault's keyfile/YubiKey material.
    db.root = group.clone();
    if target == vault.database.root.uuid {
        // Exporting the whole database: give the shared root a fresh identity
        // so importing it back does not collide with the source root group.
        db.root.uuid = *uuid::Uuid::new_v4().as_bytes();
    }
    db.meta.recycle_bin_enabled = false;
    db.meta.recycle_bin_uuid = None;
    // Keep custom icon definitions so entries in the shared group still render.
    db.meta.custom_icons = vault.database.meta.custom_icons.clone();
    let kdbx4 = db.is_kdbx4();
    vault::remap_group_attachments(&mut db.root, &mut db.attachments, kdbx4);
    let bytes = format::save(&db, &password, None)?;
    std::fs::write(&path, bytes).map_err(|e| format!("write share file: {e}"))?;
    Ok(())
}

/// Import (or re-sync) a shared KDBX group into the active database.
pub fn import_group(id: String, path: String, password: String, keyfile_path: Option<String>) -> Result<String, String> {
    let bytes = std::fs::read(&path).map_err(|e| format!("read share file: {e}"))?;
    let keyfile = keyfile_path.as_deref().map(Path::new).map(keyfile::read_keyfile).transpose()?;
    let source = format::open(&bytes, &password, keyfile)?;
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let source_uuid = source.root.uuid;
    let uuid_string = vault::uuid_string(&source_uuid);
    vault::merge_custom_icons(&mut vault.database, &source);
    // Repeat imports of the same shared group merge by UUID rather than
    // creating duplicate groups with colliding identities.
    if vault::merge_group_into(&mut vault.database, &source_uuid, &source.root).is_some() {
        vault.dirty = true;
        return Ok(uuid_string);
    }
    let mut group = source.root.clone();
    let kdbx4 = vault.database.is_kdbx4();
    vault::remap_group_attachments(&mut group, &mut vault.database.attachments, kdbx4);
    vault.database.root.groups.push(group);
    vault.dirty = true;
    Ok(uuid_string)
}

pub fn merge_database(id: String, path: String, password: String, keyfile_path: Option<String>) -> Result<i32, String> {
    let bytes = std::fs::read(&path).map_err(|e| format!("read database: {e}"))?;
    let keyfile = keyfile_path.as_deref().map(Path::new).map(keyfile::read_keyfile).transpose()?;
    let source = format::open(&bytes, &password, keyfile)?;
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let changes = vault::merge(&mut vault.database, &source);
    vault.dirty = true;
    Ok(changes as i32)
}

#[flutter_rust_bridge::frb(sync)]
pub fn export_csv(id: String) -> Result<String, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    let mut out = String::from("Group,Title,UserName,Password,URL,Notes\n");
    let root_prefix = format!("/{}", vault.database.root.name);
    for (group, entry) in vault::find_entries(&vault.database, None, "") {
        let full_path = vault::group_path(&vault.database, &group.uuid);
        let group_column = full_path
            .strip_prefix(&root_prefix)
            .unwrap_or(&full_path)
            .trim_start_matches('/')
            .to_string();
        let row = [
            group_column,
            entry.title().to_string(),
            entry.username().to_string(),
            entry.get("Password").to_string(),
            entry.get("URL").to_string(),
            entry.get("Notes").to_string(),
        ];
        out.push_str(&row.iter().map(|v| format!("\"{}\"", v.replace('"', "\"\""))).collect::<Vec<_>>().join(","));
        out.push('\n');
    }
    Ok(out)
}

pub fn verify_database(path: String, password: String, keyfile_path: Option<String>) -> Result<bool, String> {
    let bytes = std::fs::read(&path).map_err(|e| format!("read database: {e}"))?;
    let keyfile = keyfile_path.as_deref().map(Path::new).map(keyfile::read_keyfile).transpose()?;
    Ok(format::verify_key(&bytes, &password, keyfile))
}

pub fn create_keyfile(path: String) -> Result<String, String> {
    let content = keyfile::generate_keyfile_xml();
    std::fs::write(&path, content).map_err(|e| format!("write key file: {e}"))?;
    Ok(path)
}

/// List entries currently in the recycle bin.
#[flutter_rust_bridge::frb(sync)]
pub fn list_recycle_bin(id: String) -> Result<Vec<EntryRow>, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    if !vault.database.meta.recycle_bin_enabled {
        return Err("recycle bin is disabled".into());
    }
    let bin_uuid = vault.database.recycle_bin_uuid().ok_or("recycle bin not enabled")?;
    let bin = vault.database.root.find_group(&bin_uuid).ok_or("recycle bin group missing")?;
    // Deleted groups are moved into the recycle bin as whole subtrees, so
    // list entries recursively to make them visible/restorable.
    fn collect(group: &Group, db: &Database, out: &mut Vec<EntryRow>) {
        for entry in &group.entries {
            let fields: Vec<(String, String)> = entry
                .fields
                .iter()
                .map(|(k, v)| (k.clone(), v.text.clone()))
                .collect();
            out.push(EntryRow {
                uuid: vault::uuid_string(&entry.uuid),
                group_uuid: vault::uuid_string(&group.uuid),
                group_path: vault::group_path(db, &group.uuid),
                title: entry.title().to_string(),
                username: entry.username().to_string(),
                url: entry.get("URL").to_string(),
                tags: entry.tags.clone(),
                icon_id: entry.icon_id as i32,
                has_totp: totp::config_for_fields(&fields).is_some(),
                expired: is_expired(&entry.times),
            });
        }
        for child in &group.groups {
            collect(child, db, out);
        }
    }
    let mut out = Vec::new();
    collect(bin, &vault.database, &mut out);
    Ok(out)
}

/// Restore an entry from the recycle bin to a target group, clearing its
/// DeletedObjects record so KeePass/KeePassXC see it as a live entry again.
pub fn restore_from_recycle(id: String, uuid: String, group_uuid: String) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let target = vault::parse_uuid(&uuid).ok_or("invalid entry uuid")?;
    let destination = vault::parse_uuid(&group_uuid).ok_or("invalid group uuid")?;
    let bin_uuid = vault.database.recycle_bin_uuid().ok_or("recycle bin not enabled")?;
    if in_recycle_bin(&vault.database, &destination) {
        return Err("cannot restore into the recycle bin".into());
    }
    if vault.database.root.find_group(&destination).is_none() {
        return Err("group not found".into());
    }
    let entry = {
        let bin = vault.database.root.find_group_mut(&bin_uuid).ok_or("recycle bin group missing")?;
        // Entries in a deleted group also live under the recycle bin; search recursively.
        bin.remove_entry(&target).ok_or("entry not in recycle bin")?
    };
    let group = vault.database.root.find_group_mut(&destination).ok_or("group not found")?;
    group.entries.push(entry);
    vault.database.deleted_objects.retain(|(u, _)| u != &target);
    vault.dirty = true;
    Ok(())
}

/// Permanently delete everything in the recycle bin.
pub fn empty_recycle_bin(id: String) -> Result<(), String> {
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let bin_uuid = vault.database.recycle_bin_uuid().ok_or("recycle bin not enabled")?;
    let bin = vault.database.root.find_group_mut(&bin_uuid).ok_or("recycle bin group missing")?;
    bin.entries.clear();
    bin.groups.clear();
    vault.dirty = true;
    Ok(())
}

/// Parse a complete CSV document (RFC 4180 style: quoted fields may contain
/// commas, doubled quotes and newlines).
fn parse_csv(content: &str) -> Vec<Vec<String>> {
    let mut records = Vec::new();
    let mut record: Vec<String> = Vec::new();
    let mut field = String::new();
    let mut quoted = false;
    let mut chars = content.chars().peekable();
    while let Some(c) = chars.next() {
        if quoted {
            if c == '"' {
                if chars.peek() == Some(&'"') {
                    field.push('"');
                    chars.next();
                } else {
                    quoted = false;
                }
            } else {
                field.push(c);
            }
        } else {
            match c {
                '"' if field.is_empty() => quoted = true,
                ',' => {
                    record.push(std::mem::take(&mut field));
                }
                '\r' => {
                    if chars.peek() == Some(&'\n') {
                        chars.next();
                    }
                    record.push(std::mem::take(&mut field));
                    records.push(std::mem::take(&mut record));
                }
                '\n' => {
                    record.push(std::mem::take(&mut field));
                    records.push(std::mem::take(&mut record));
                }
                _ => field.push(c),
            }
        }
    }
    if !field.is_empty() || !record.is_empty() {
        record.push(field);
        records.push(record);
    }
    records
        .into_iter()
        .filter(|r| r.iter().any(|c| !c.trim().is_empty()))
        .collect()
}

/// Parse a KeePassXC-style CSV file (Group,Title,UserName,Password,URL,Notes)
/// and import its rows into the active database.
pub fn import_csv(id: String, path: String, target_group: Option<String>) -> Result<i32, String> {
    let content = std::fs::read_to_string(&path).map_err(|e| format!("read csv: {e}"))?;
    let mut records = parse_csv(content.strip_prefix('\u{feff}').unwrap_or(&content)).into_iter();
    let header = records.next().ok_or("empty csv")?;
    let col = |name: &str| header.iter().position(|h| h.trim().eq_ignore_ascii_case(name));
    let (gi, ti, ui, pi, li, ni) = (
        col("Group"), col("Title"), col("UserName"),
        col("Password"), col("URL"), col("Notes"),
    );
    let mut guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get_mut(&id)?;
    let target = target_group.as_deref().and_then(vault::parse_uuid);
    let mut count = 0;
    for cells in records {
        let get = |idx: Option<usize>| -> String {
            idx.and_then(|i| cells.get(i)).cloned().unwrap_or_default()
        };
        let mut entry = Entry::new();
        entry.set("Title", get(ti), None);
        entry.set("UserName", get(ui), None);
        entry.set("Password", get(pi), Some(true));
        entry.set("URL", get(li), None);
        let notes = get(ni);
        if !notes.is_empty() { entry.set("Notes", notes, None); }
        let tags = get(col("Tags"));
        if !tags.is_empty() { entry.tags = tags; }
        let group_name = get(gi);
        let group = if let Some(t) = target {
            vault.database.root.find_group_mut(&t)
        } else if group_name.is_empty() {
            Some(&mut vault.database.root)
        } else {
            // Find or create a top-level group with this name.
            let parts: Vec<&str> = group_name.split('/').map(str::trim).filter(|s| !s.is_empty()).collect();
            if parts.is_empty() {
                Some(&mut vault.database.root)
            } else {
                let first = parts[0].to_string();
                if !vault.database.root.groups.iter().any(|g| g.name == first) {
                    vault.database.root.groups.push(Group::new(first.clone()));
                }
                let g = vault.database.root.groups.iter_mut().find(|g| g.name == first).unwrap();
                let mut current = g;
                for part in parts.iter().skip(1) {
                    let name = (*part).to_string();
                    if !current.groups.iter().any(|g| g.name == name) {
                        current.groups.push(Group::new(name.clone()));
                    }
                    current = current.groups.iter_mut().find(|g| g.name == name).unwrap();
                }
                Some(current)
            }
        };
        if let Some(g) = group { g.entries.push(entry); count += 1; }
    }
    if count > 0 { vault.dirty = true; }
    Ok(count)
}

/// Analyze password health across all entries.
#[flutter_rust_bridge::frb(sync)]
pub fn health_report(id: String) -> Result<HealthReport, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    use std::collections::HashMap;
    let mut by_password: HashMap<String, Vec<(String, String)>> = HashMap::new();
    let mut issues = Vec::new();
    let (mut weak, mut reused, mut expired, mut empty, mut no_username) = (0, 0, 0, 0, 0);
    let mut common = 0;
    let mut total = 0;
    for (_group, entry) in vault::find_entries(&vault.database, None, "") {
        total += 1;
        let uuid = vault::uuid_string(&entry.uuid);
        let title = entry.title().to_string();
        let password = entry.get("Password").to_string();
        if entry.username().is_empty() {
            no_username += 1;
            issues.push(HealthIssue {
                uuid: uuid.clone(), title: title.clone(),
                kind: "no_username".into(), detail: "未设置用户名".into(),
            });
        }
        if is_expired(&entry.times) {
            expired += 1;
            issues.push(HealthIssue {
                uuid: uuid.clone(), title: title.clone(),
                kind: "expired".into(), detail: "条目已过期".into(),
            });
        }
        if password.is_empty() {
            empty += 1;
            issues.push(HealthIssue {
                uuid: uuid.clone(), title: title.clone(),
                kind: "empty".into(), detail: "密码为空".into(),
            });
        } else {
            let (score, label) = generator::strength(&password);
            if generator::is_common_password(&password) {
                common += 1;
                issues.push(HealthIssue {
                    uuid: uuid.clone(), title: title.clone(),
                    kind: "common".into(), detail: "密码属于常见弱密码（离线检查）".into(),
                });
            }
            if score < 60 {
                weak += 1;
                issues.push(HealthIssue {
                    uuid: uuid.clone(), title: title.clone(),
                    kind: "weak".into(), detail: format!("密码强度：{label}"),
                });
            }
            by_password.entry(password).or_default().push((uuid.clone(), title.clone()));
        }
    }
    for (_, items) in by_password {
        if items.len() > 1 {
            reused += items.len() as i32;
            for (uuid, title) in items {
                issues.push(HealthIssue {
                    uuid, title, kind: "reused".into(), detail: "密码被多个条目重复使用".into(),
                });
            }
        }
    }
    Ok(HealthReport {
        total_entries: total,
        weak, reused, expired, empty, no_username,
        common,
        issues,
    })
}
/// Generate a printable HTML export of all entries.
#[flutter_rust_bridge::frb(sync)]
pub fn export_html(id: String) -> Result<String, String> {
    let guard = vault::manager().lock().map_err(|e| e.to_string())?;
    let vault = guard.get(&id)?;
    let mut out = String::from("<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>Gardecrin Export</title>");
    out.push_str("<style>body{font-family:sans-serif;margin:2rem}table{border-collapse:collapse;width:100%}th,td{border:1px solid #ccc;padding:6px;text-align:left}th{background:#eee}</style></head><body>");
    out.push_str(&format!("<h1>{}</h1>", esc(&vault.database.meta.database_name)));
    out.push_str("<table><tr><th>Group</th><th>Title</th><th>UserName</th><th>Password</th><th>URL</th><th>Notes</th></tr>");
    fn esc(s: &str) -> String {
        s.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;").replace('"', "&quot;")
    }
    for (group, entry) in vault::find_entries(&vault.database, None, "") {
        let row = [
            vault::group_path(&vault.database, &group.uuid),
            entry.title().to_string(),
            entry.username().to_string(),
            entry.get("Password").to_string(),
            entry.get("URL").to_string(),
            entry.get("Notes").to_string(),
        ];
        out.push_str("<tr>");
        for v in &row { out.push_str(&format!("<td>{}</td>", esc(v))); }
        out.push_str("</tr>");
    }
    out.push_str("</table></body></html>");
    Ok(out)
}

#[allow(dead_code)]
fn _unused_cipher(c: OuterCipher) -> &'static str { c.name() }

#[allow(dead_code)]
fn _unused_crypto() -> [u8; 32] { crypto::random_bytes(32).try_into().unwrap() }

#[allow(dead_code)]
fn _unused_guard(_g: MutexGuard<'_, VaultManager>) {}
