use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};

use crate::core::crypto::{OuterCipher, KDF_ARGON2ID};
use crate::core::format;
use crate::core::keyfile;
use crate::core::model::*;

pub struct Vault {
    pub id: String,
    pub path: PathBuf,
    pub database: Database,
    /// Keyfile key component only (without any extra hardware key).
    pub keyfile: Option<Vec<u8>>,
    /// Extra key component such as a YubiKey challenge-response derived key.
    pub extra_key: Option<Vec<u8>>,
    pub password: String,
    pub dirty: bool,
}

#[derive(Default)]
pub struct VaultManager {
    vaults: HashMap<String, Vault>,
    counter: u64,
}

static MANAGER: OnceLock<Mutex<VaultManager>> = OnceLock::new();

pub fn manager() -> &'static Mutex<VaultManager> {
    MANAGER.get_or_init(|| Mutex::new(VaultManager::default()))
}

impl VaultManager {
    fn next_id(&mut self) -> String {
        self.counter += 1;
        format!("vault-{}", self.counter)
    }

    pub fn get(&self, id: &str) -> Result<&Vault, String> {
        self.vaults.get(id).ok_or_else(|| "database session not found".into())
    }

    pub fn get_mut(&mut self, id: &str) -> Result<&mut Vault, String> {
        self.vaults.get_mut(id).ok_or_else(|| "database session not found".into())
    }

    pub fn values(&self) -> impl Iterator<Item = &Vault> {
        self.vaults.values()
    }

    pub fn insert(&mut self, vault: Vault) -> String {
        let id = self.next_id();
        let mut vault = vault;
        vault.id = id.clone();
        self.vaults.insert(id.clone(), vault);
        id
    }

    pub fn remove(&mut self, id: &str) -> Option<Vault> {
        self.vaults.remove(id)
    }

    pub fn clear_all(&mut self) {
        self.vaults.clear();
    }

    pub fn paths(&self) -> Vec<String> {
        self.vaults.values().map(|v| v.path.to_string_lossy().into_owned()).collect()
    }

    pub fn open(&mut self, path: &Path, password: &str, keyfile_path: Option<&Path>) -> Result<String, String> {
        self.open_with_extra(path, password, keyfile_path, None)
    }

    pub fn open_with_extra(&mut self, path: &Path, password: &str, keyfile_path: Option<&Path>, extra: Option<&[u8]>) -> Result<String, String> {
        let bytes = std::fs::read(path).map_err(|e| format!("read database: {e}"))?;
        let keyfile = keyfile_path.map(keyfile::read_keyfile).transpose()?;
        let extra_key = extra.map(|e| e.to_vec());
        let database = format::open_with_extra(&bytes, password, keyfile.clone(), extra)?;
        let id = self.insert(Vault {
            id: String::new(),
            path: path.to_path_buf(),
            database,
            keyfile,
            extra_key,
            password: password.to_string(),
            dirty: false,
        });
        Ok(id)
    }

    pub fn create(
        &mut self,
        path: &Path,
        password: &str,
        keyfile_path: Option<&Path>,
        name: &str,
        kdf_name: &str,
        cipher_name: &str,
        memory_mb: u64,
        iterations: u64,
    ) -> Result<String, String> {
        self.create_with_extra(path, password, keyfile_path, name, kdf_name, cipher_name, memory_mb, iterations, None)
    }

    pub fn create_with_extra(
        &mut self,
        path: &Path,
        password: &str,
        keyfile_path: Option<&Path>,
        name: &str,
        kdf_name: &str,
        cipher_name: &str,
        memory_mb: u64,
        iterations: u64,
        extra: Option<&[u8]>,
    ) -> Result<String, String> {
        // Never overwrite an existing file when creating: a wrong path pick
        // must not destroy the user's existing vault.
        if path.exists() {
            return Err(format!("file already exists: {}", path.display()));
        }
        let memory_mb = memory_mb.max(1);
        let iterations = iterations.max(1);
        let kdf = if kdf_name.eq_ignore_ascii_case("argon2id") {
            Kdf::Argon2id {
                salt: crate::core::crypto::random_bytes(32),
                memory: memory_mb.saturating_mul(1024 * 1024),
                iterations,
                parallelism: 2,
                version: 0x13,
            }
        } else if kdf_name.eq_ignore_ascii_case("argon2d") {
            Kdf::Argon2d {
                salt: crate::core::crypto::random_bytes(32),
                memory: memory_mb.saturating_mul(1024 * 1024),
                iterations,
                parallelism: 2,
                version: 0x13,
            }
        } else {
            Kdf::Aes { seed: crate::core::crypto::random_bytes(32), rounds: iterations.max(6000) }
        };
        let cipher = match cipher_name.to_ascii_lowercase().as_str() {
            "chacha20" => OuterCipher::ChaCha20,
            "twofish" => OuterCipher::TwofishCbc,
            _ => OuterCipher::Aes256Cbc,
        };
        let database = Database::new(name, kdf, cipher);
        let keyfile = keyfile_path.map(keyfile::read_keyfile).transpose()?;
        let extra_key = extra.map(|e| e.to_vec());
        let bytes = format::save_with_extra(&database, password, keyfile.clone(), extra)?;
        atomic_write(path, &bytes)?;
        let id = self.insert(Vault {
            id: String::new(),
            path: path.to_path_buf(),
            database,
            keyfile,
            extra_key,
            password: password.to_string(),
            dirty: false,
        });
        Ok(id)
    }

    pub fn save(&mut self, id: &str, path: Option<&Path>) -> Result<(), String> {
        let vault = self.get_mut(id)?;
        let bytes = format::save_with_extra(
            &vault.database,
            &vault.password,
            vault.keyfile.clone(),
            vault.extra_key.as_deref(),
        )?;
        let target = path.map(Path::to_path_buf).unwrap_or_else(|| vault.path.clone());
        if let Some(parent) = target.parent() {
            std::fs::create_dir_all(parent).map_err(|e| format!("create directory: {e}"))?;
        }
        atomic_write(&target, &bytes)?;
        // Save As makes the new file the current vault file (matching KeePassXC);
        // subsequent saves must not silently write to the old location.
        vault.path = target;
        vault.dirty = false;
        Ok(())
    }

    pub fn change_password(&mut self, id: &str, password: &str, keyfile_path: Option<&Path>) -> Result<(), String> {
        let keyfile = keyfile_path.map(keyfile::read_keyfile).transpose()?;
        {
            let vault = self.get_mut(id)?;
            vault.password = password.to_string();
            vault.keyfile = keyfile;
            // extra_key (e.g. YubiKey challenge-response) is preserved.
            vault.database.meta.master_key_changed =
                chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true);
            vault.dirty = true;
        }
        self.save(id, None)
    }
}

fn atomic_write(path: &Path, bytes: &[u8]) -> Result<(), String> {
    let tmp = path.with_extension("kdbx.tmp");
    let atomic = (|| -> Result<(), String> {
        std::fs::write(&tmp, bytes).map_err(|e| format!("write database: {e}"))?;
        if path.exists() {
            let backup = path.with_extension("kdbx.bak");
            let _ = std::fs::copy(path, backup);
        }
        std::fs::rename(&tmp, path).map_err(|e| format!("replace database: {e}"))?;
        Ok(())
    })();
    if atomic.is_ok() {
        return Ok(());
    }
    // macOS App Sandbox grants access only to the exact URL the user picked
    // through the save panel. A sibling temp file is not authorized, so fall
    // back to writing the chosen file in place.
    let _ = std::fs::remove_file(&tmp);
    std::fs::write(path, bytes).map_err(|e| format!("write database: {e}"))
}

pub fn uuid_string(uuid: &[u8; 16]) -> String {
    uuid::Uuid::from_bytes(*uuid).to_string()
}

pub fn parse_uuid(text: &str) -> Option<[u8; 16]> {
    uuid::Uuid::parse_str(text).ok().map(|u| *u.as_bytes())
}

pub fn group_path(db: &Database, target: &[u8; 16]) -> String {
    fn walk(group: &Group, target: &[u8; 16], trail: &mut Vec<String>) -> bool {
        trail.push(group.name.clone());
        if &group.uuid == target {
            return true;
        }
        for child in &group.groups {
            if walk(child, target, trail) {
                return true;
            }
        }
        trail.pop();
        false
    }
    let mut trail = Vec::new();
    walk(&db.root, target, &mut trail);
    if trail.is_empty() { "/".into() } else { format!("/{}", trail.join("/")) }
}

pub fn mark_dirty(vault: &mut Vault) {
    vault.dirty = true;
    if let Some((_, t)) = vault.database.root.entries.first().map(|e| (&e.uuid, &e.times)) {
        let _ = t;
    }
}

pub fn collect_groups(db: &Database) -> Vec<(String, String, usize, usize)> {
    fn walk(group: &Group, depth: usize, out: &mut Vec<(String, String, usize, usize)>) {
        out.push((uuid_string(&group.uuid), group.name.clone(), depth, group.entry_count()));
        for child in &group.groups {
            walk(child, depth + 1, out);
        }
    }
    let mut out = Vec::new();
    walk(&db.root, 0, &mut out);
    out
}

pub fn find_entries<'a>(
    db: &'a Database,
    group_filter: Option<&[u8; 16]>,
    query: &str,
) -> Vec<(&'a Group, &'a Entry)> {
    // Supported query syntax (space-separated terms are ANDed):
    //   title:xxx  user:xxx  url:xxx  tag:xxx  notes:xxx  field:Key=Value
    //   plain text searches all field values and tags.
    let terms: Vec<(Option<String>, String)> = query
        .trim()
        .split_whitespace()
        .filter_map(|token| {
            if let Some((prefix, value)) = token.split_once(':') {
                let key = prefix.to_ascii_lowercase();
                if matches!(key.as_str(), "title" | "user" | "url" | "tag" | "notes" | "field") {
                    return Some((Some(key), value.to_ascii_lowercase()));
                }
            }
            Some((None, token.to_ascii_lowercase()))
        })
        .collect();

    fn entry_matches(entry: &Entry, terms: &[(Option<String>, String)]) -> bool {
        let get = |key: &str| -> String {
            entry.fields.iter().find(|(k, _)| k.eq_ignore_ascii_case(key))
                .map(|(_, v)| v.text.to_ascii_lowercase()).unwrap_or_default()
        };
        let all = entry.fields.iter().map(|(_, v)| v.text.to_ascii_lowercase())
            .chain(std::iter::once(entry.tags.to_ascii_lowercase()))
            .collect::<Vec<_>>().join(" ");
        terms.iter().all(|(scope, needle)| {
            if needle.is_empty() { return true; }
            match scope.as_deref() {
                Some("title") => get("Title").contains(needle),
                Some("user") => entry.username().to_ascii_lowercase().contains(needle),
                Some("url") => get("URL").contains(needle),
                Some("tag") => entry.tags.to_ascii_lowercase().contains(needle),
                Some("notes") => get("Notes").contains(needle),
                Some("field") => {
                    if let Some((k, v)) = needle.split_once('=') {
                        get(k).contains(v)
                    } else {
                        all.contains(needle)
                    }
                }
                _ => all.contains(needle),
            }
        })
    }

    fn collect<'a>(
        group: &'a Group,
        terms: &[(Option<String>, String)],
        skip_bin: Option<[u8; 16]>,
        out: &mut Vec<(&'a Group, &'a Entry)>,
    ) {
        for entry in &group.entries {
            if terms.is_empty() || entry_matches(entry, terms) {
                out.push((group, entry));
            }
        }
        for child in &group.groups {
            if skip_bin == Some(child.uuid) {
                continue;
            }
            collect(child, terms, skip_bin, out);
        }
    }
    // Entries in the recycle bin are deleted entries: exclude them from
    // normal lists/search/reports/export, unless that subtree is explicitly
    // selected. (The recycle bin group may still exist after it is disabled.)
    let skip_bin = db.recycle_bin_uuid();
    let mut out = Vec::new();
    match group_filter {
        // Only walk the selected group subtree; siblings must never leak into
        // the result (a previous shared flag caused exactly that).
        Some(target) => {
            if let Some(group) = db.root.find_group(target) {
                collect(group, &terms, skip_bin, &mut out);
            }
        }
        None => collect(&db.root, &terms, skip_bin, &mut out),
    }
    out
}

fn remap_entry_attachments(entry: &mut Entry, pool: &mut Vec<Vec<u8>>, kdbx4: bool) {
    for att in &mut entry.attachments {
        if kdbx4 {
            let data = std::mem::take(&mut att.data);
            let idx = if let Some(pos) = pool.iter().position(|d| d == &data) {
                pos
            } else {
                pool.push(data.clone());
                pool.len() - 1
            };
            att.reference = idx;
            att.data = data;
        } else {
            att.reference = usize::MAX;
        }
    }
    for history in &mut entry.history {
        remap_entry_attachments(history, pool, kdbx4);
    }
}

/// Rewrite attachment references of a cloned group to target the destination
/// database's binary pool (KDBX4) or inline storage (KDBX3).
pub fn remap_group_attachments(group: &mut Group, pool: &mut Vec<Vec<u8>>, kdbx4: bool) {
    for entry in &mut group.entries {
        remap_entry_attachments(entry, pool, kdbx4);
    }
    for child in &mut group.groups {
        remap_group_attachments(child, pool, kdbx4);
    }
}

/// Rebuild the KDBX4 attachment pool from only the attachments still
/// referenced by entries/history, dropping deleted binary data.
pub fn compact_attachments(db: &mut Database) {
    if !db.is_kdbx4() {
        return;
    }
    let old_pool = db.attachments.clone();
    let Database { root, attachments, header_attachments, .. } = db;
    fn fix_entry(entry: &mut Entry, old: &[Vec<u8>], new: &mut Vec<Vec<u8>>) {
        for att in &mut entry.attachments {
            let data = if !att.data.is_empty() {
                att.data.clone()
            } else if att.reference < old.len() {
                old[att.reference].clone()
            } else {
                Vec::new()
            };
            let idx = if let Some(pos) = new.iter().position(|d| d == &data) {
                pos
            } else {
                new.push(data.clone());
                new.len() - 1
            };
            att.reference = idx;
            att.data = data;
        }
        for history in &mut entry.history {
            fix_entry(history, old, new);
        }
    }
    fn walk(group: &mut Group, old: &[Vec<u8>], new: &mut Vec<Vec<u8>>) {
        for entry in &mut group.entries {
            fix_entry(entry, old, new);
        }
        for child in &mut group.groups {
            walk(child, old, new);
        }
    }
    let mut new_pool = Vec::new();
    walk(root, &old_pool, &mut new_pool);
    *attachments = new_pool;
    header_attachments.clear();
}

fn merge_group_tree(
    target: &mut Group,
    source: &Group,
    pool: &mut Vec<Vec<u8>>,
    kdbx4: bool,
    ignore_entries: &HashSet<[u8; 16]>,
    changes: &mut usize,
) {
    if target.name != source.name || source.times.modified > target.times.modified {
        target.name = source.name.clone();
        target.icon_id = source.icon_id;
        target.times = source.times.clone();
        *changes += 1;
    }
    for entry in &source.entries {
        // An older moved copy that lost to a newer copy elsewhere in target.
        if ignore_entries.contains(&entry.uuid) {
            continue;
        }
        if let Some(existing) = target.entries.iter_mut().find(|e| e.uuid == entry.uuid) {
            if entry.times.modified > existing.times.modified {
                let mut history = std::mem::take(&mut existing.history);
                history.push(existing.clone());
                let mut replacement = entry.clone();
                replacement.history = history;
                remap_entry_attachments(&mut replacement, pool, kdbx4);
                *existing = replacement;
                *changes += 1;
            }
        } else {
            let mut added = entry.clone();
            remap_entry_attachments(&mut added, pool, kdbx4);
            target.entries.push(added);
            *changes += 1;
        }
    }
    for group in &source.groups {
        if let Some(existing) = target.groups.iter_mut().find(|g| g.uuid == group.uuid) {
            merge_group_tree(existing, group, pool, kdbx4, ignore_entries, changes);
        } else {
            let mut added = group.clone();
            remap_group_attachments(&mut added, pool, kdbx4);
            target.groups.push(added);
            *changes += 1;
        }
    }
}

/// Copy custom icon definitions from source that are not already present.
pub fn merge_custom_icons(target: &mut Database, source: &Database) {
    for icon in &source.meta.custom_icons {
        if !target.meta.custom_icons.iter().any(|i| i.uuid == icon.uuid) {
            target.meta.custom_icons.push(icon.clone());
        }
    }
}

pub fn merge(target: &mut Database, source: &Database) -> usize {
    let mut changes = 0;
    for (uuid, time) in &source.deleted_objects {
        if let Some(existing) = target.deleted_objects.iter_mut().find(|(u, _)| u == uuid) {
            if time > &existing.1 {
                existing.1 = time.clone();
            }
        } else {
            target.deleted_objects.push((*uuid, time.clone()));
        }
    }
    // UUIDs still alive in the source tree (including recycle bin) must not be
    // treated as permanent deletions.
    fn live_uuids(group: &Group, out: &mut HashMap<[u8; 16], ()>) {
        out.insert(group.uuid, ());
        for e in &group.entries {
            out.insert(e.uuid, ());
        }
        for g in &group.groups {
            live_uuids(g, out);
        }
    }
    let mut live = HashMap::new();
    live_uuids(&source.root, &mut live);
    let deletions: HashMap<[u8; 16], String> = source
        .deleted_objects
        .iter()
        .filter(|(uuid, _)| !live.contains_key(uuid))
        .cloned()
        .collect();

    fn find_entry_location(group: &Group, uuid: &[u8; 16]) -> Option<([u8; 16], String)> {
        for e in &group.entries {
            if &e.uuid == uuid {
                return Some((group.uuid, e.times.modified.clone()));
            }
        }
        for g in &group.groups {
            if let Some(found) = find_entry_location(g, uuid) {
                return Some(found);
            }
        }
        None
    }
    fn collect_source_entries(
        group: &Group,
        out: &mut Vec<([u8; 16], String, [u8; 16])>,
    ) {
        for e in &group.entries {
            out.push((e.uuid, e.times.modified.clone(), group.uuid));
        }
        for g in &group.groups {
            collect_source_entries(g, out);
        }
    }
    let mut ignore_entries: HashSet<[u8; 16]> = HashSet::new();
    let mut source_entries = Vec::new();
    collect_source_entries(&source.root, &mut source_entries);
    for (uuid, modified, source_group) in source_entries {
        if let Some((target_group, target_modified)) = find_entry_location(&target.root, &uuid) {
            if target_group != source_group {
                // On timestamp ties prefer the source grouping; duplicates are
                // worse than a same-second move being replayed.
                if modified >= target_modified {
                    // The entry was moved in the (newer) source database.
                    if target.root.remove_entry(&uuid).is_some() {
                        changes += 1;
                    }
                } else {
                    // Target has a newer copy; don't re-add the stale source copy.
                    ignore_entries.insert(uuid);
                }
            }
        }
    }
    merge_custom_icons(target, source);

    let kdbx4 = target.is_kdbx4();
    {
        let Database { root, attachments, .. } = target;
        merge_group_tree(root, &source.root, attachments, kdbx4, &ignore_entries, &mut changes);
    }

    fn deletion_wins(deletion: &str, modified: &str) -> bool {
        match (
            chrono::DateTime::parse_from_rfc3339(deletion),
            chrono::DateTime::parse_from_rfc3339(modified),
        ) {
            (Ok(d), Ok(m)) => d >= m,
            _ => true,
        }
    }
    fn apply_deletions(
        group: &mut Group,
        deletions: &HashMap<[u8; 16], String>,
        changes: &mut usize,
    ) {
        let before = group.entries.len();
        group.entries.retain(|e| match deletions.get(&e.uuid) {
            Some(time) => !deletion_wins(time, &e.times.modified),
            None => true,
        });
        *changes += before - group.entries.len();
        let before_groups = group.groups.len();
        group.groups.retain_mut(|g| match deletions.get(&g.uuid) {
            Some(time) if deletion_wins(time, &g.times.modified) => false,
            _ => {
                apply_deletions(g, deletions, changes);
                true
            }
        });
        *changes += before_groups - group.groups.len();
    }
    if !deletions.is_empty() {
        apply_deletions(&mut target.root, &deletions, &mut changes);
    }
    if kdbx4 {
        compact_attachments(target);
    }
    changes
}

/// Merge a source group into an existing target group with the same UUID.
/// Returns `None` when no matching group exists in the target database.
pub fn merge_group_into(db: &mut Database, group_uuid: &[u8; 16], source: &Group) -> Option<usize> {
    let kdbx4 = db.is_kdbx4();
    let Database { root, attachments, .. } = db;
    if &root.uuid == group_uuid {
        return None;
    }
    if root.find_group(group_uuid).is_none() {
        return None;
    }
    let mut changes = 0;
    let ignore = HashSet::new();
    if let Some(existing) = root.find_group_mut(group_uuid) {
        merge_group_tree(existing, source, attachments, kdbx4, &ignore, &mut changes);
    }
    Some(changes)
}

pub fn kdf_uuid_name(kdf: &Kdf) -> &'static str {
    match kdf {
        Kdf::Aes { .. } => crate::core::crypto::KDF_AES,
        Kdf::Argon2d { .. } => crate::core::crypto::KDF_ARGON2D,
        Kdf::Argon2id { .. } => KDF_ARGON2ID,
    }
}
