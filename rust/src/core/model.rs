use crate::core::crypto::{InnerCipherKind, OuterCipher};

#[derive(Clone, Debug)]
pub enum Kdf {
    Aes { seed: Vec<u8>, rounds: u64 },
    Argon2d { salt: Vec<u8>, memory: u64, iterations: u64, parallelism: u32, version: u32 },
    Argon2id { salt: Vec<u8>, memory: u64, iterations: u64, parallelism: u32, version: u32 },
}

impl Kdf {
    pub fn name(&self) -> &'static str {
        match self {
            Kdf::Aes { .. } => "AES-KDF",
            Kdf::Argon2d { .. } => "Argon2d",
            Kdf::Argon2id { .. } => "Argon2id",
        }
    }

    pub fn uuid(&self) -> [u8; 16] {
        let s = match self {
            Kdf::Aes { .. } => crate::core::crypto::KDF_AES,
            Kdf::Argon2d { .. } => crate::core::crypto::KDF_ARGON2D,
            Kdf::Argon2id { .. } => crate::core::crypto::KDF_ARGON2ID,
        };
        hex::decode(s).unwrap().try_into().unwrap()
    }

    pub fn variant_dict(&self) -> crate::core::variant::VariantDict {
        use crate::core::variant::{VariantDict, VariantValue};
        let mut d = VariantDict::new();
        match self {
            Kdf::Aes { seed, rounds } => {
                d.insert("$UUID".into(), VariantValue::Bytes(self.uuid().to_vec()));
                d.insert("S".into(), VariantValue::Bytes(seed.clone()));
                d.insert("R".into(), VariantValue::U64(*rounds));
            }
            Kdf::Argon2d { salt, memory, iterations, parallelism, version }
            | Kdf::Argon2id { salt, memory, iterations, parallelism, version } => {
                d.insert("$UUID".into(), VariantValue::Bytes(self.uuid().to_vec()));
                d.insert("S".into(), VariantValue::Bytes(salt.clone()));
                d.insert("P".into(), VariantValue::U32(*parallelism));
                d.insert("M".into(), VariantValue::U64(*memory));
                d.insert("I".into(), VariantValue::U64(*iterations));
                d.insert("V".into(), VariantValue::U32(*version));
            }
        }
        d
    }
}

#[derive(Clone, Debug, Default)]
pub struct Times {
    pub created: String,
    pub modified: String,
    pub accessed: String,
    pub expires: String,
    pub expiry: String,
    pub usage_count: u64,
}

impl Times {
    pub fn now() -> Self {
        let now = chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true);
        Self {
            created: now.clone(),
            modified: now.clone(),
            accessed: now.clone(),
            expires: "False".into(),
            expiry: now,
            usage_count: 0,
        }
    }

    pub fn touch(&mut self) {
        self.modified = chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true);
        self.usage_count += 1;
    }
}

#[derive(Clone, Debug)]
pub struct Value {
    pub text: String,
    pub protected: bool,
}

impl Value {
    pub fn plain(text: impl Into<String>) -> Self {
        Self { text: text.into(), protected: false }
    }

    pub fn secret(text: impl Into<String>) -> Self {
        Self { text: text.into(), protected: true }
    }
}

#[derive(Clone, Debug, Default)]
pub struct Attachment {
    pub name: String,
    /// Index into Database::attachments (KDBX4) or raw data (KDBX3).
    pub reference: usize,
    pub data: Vec<u8>,
}

#[derive(Clone, Debug, Default)]
pub struct AutoType {
    pub enabled: bool,
    pub data_transfer_obfuscation: bool,
    pub default_sequence: String,
    pub sequences: Vec<(String, String)>,
}

#[derive(Clone, Debug)]
pub struct Entry {
    pub uuid: [u8; 16],
    pub icon_id: u32,
    pub custom_icon_uuid: Option<[u8; 16]>,
    pub foreground: String,
    pub background: String,
    pub override_url: String,
    pub tags: String,
    pub times: Times,
    pub fields: Vec<(String, Value)>,
    pub attachments: Vec<Attachment>,
    pub auto_type: AutoType,
    pub history: Vec<Entry>,
}

impl Entry {
    pub fn new() -> Self {
        Self {
            uuid: *uuid::Uuid::new_v4().as_bytes(),
            icon_id: 0,
            custom_icon_uuid: None,
            foreground: String::new(),
            background: String::new(),
            override_url: String::new(),
            tags: String::new(),
            times: Times::now(),
            fields: vec![
                ("Title".into(), Value::plain("")),
                ("UserName".into(), Value::plain("")),
                ("Password".into(), Value::secret("")),
                ("URL".into(), Value::plain("")),
                ("Notes".into(), Value::plain("")),
            ],
            attachments: Vec::new(),
            auto_type: AutoType::default(),
            history: Vec::new(),
        }
    }

    pub fn get(&self, key: &str) -> &str {
        self.fields.iter().find(|(k, _)| k == key).map(|(_, v)| v.text.as_str()).unwrap_or("")
    }

    pub fn set(&mut self, key: &str, value: String, protected: Option<bool>) {
        if let Some((_, v)) = self.fields.iter_mut().find(|(k, _)| k == key) {
            v.text = value;
            if let Some(p) = protected {
                v.protected = p;
            }
        } else {
            self.fields.push((
                key.into(),
                Value { text: value, protected: protected.unwrap_or(false) },
            ));
        }
    }

    pub fn title(&self) -> &str {
        self.get("Title")
    }

    pub fn username(&self) -> &str {
        let u = self.get("UserName");
        if u.is_empty() { self.get("User Name") } else { u }
    }
}

#[derive(Clone, Debug)]
pub struct CustomIcon {
    pub uuid: [u8; 16],
    pub data: Vec<u8>,
}

#[derive(Clone, Debug, Default)]
pub struct Meta {
    pub generator: String,
    pub database_name: String,
    pub database_description: String,
    pub default_user_name: String,
    pub maintenance_history_days: u32,
    pub color: String,
    pub master_key_changed: String,
    pub master_key_change_rec: i32,
    pub master_key_change_force: i32,
    pub protect_title: bool,
    pub protect_user_name: bool,
    pub protect_password: bool,
    pub protect_url: bool,
    pub protect_notes: bool,
    pub recycle_bin_enabled: bool,
    pub recycle_bin_uuid: Option<[u8; 16]>,
    pub recycle_bin_changed: String,
    pub entry_templates_group_uuid: Option<[u8; 16]>,
    pub last_selected_group: Option<[u8; 16]>,
    pub last_top_visible_group: Option<[u8; 16]>,
    pub history_max_items: u32,
    pub history_max_size: u64,
    pub custom_data: Vec<(String, String)>,
    pub custom_icons: Vec<CustomIcon>,
    pub meta_binaries: Vec<(String, Vec<u8>)>,
}

#[derive(Clone, Debug)]
pub struct Group {
    pub uuid: [u8; 16],
    pub name: String,
    pub icon_id: u32,
    pub custom_icon_uuid: Option<[u8; 16]>,
    pub notes: String,
    pub times: Times,
    pub is_expanded: bool,
    pub default_auto_type_sequence: String,
    pub enable_auto_type: Option<bool>,
    pub enable_searching: Option<bool>,
    pub last_top_visible_entry: Option<[u8; 16]>,
    pub custom_data: Vec<(String, String)>,
    pub entries: Vec<Entry>,
    pub groups: Vec<Group>,
}

impl Group {
    pub fn new(name: impl Into<String>) -> Self {
        Self {
            uuid: *uuid::Uuid::new_v4().as_bytes(),
            name: name.into(),
            icon_id: 48,
            custom_icon_uuid: None,
            notes: String::new(),
            times: Times::now(),
            is_expanded: true,
            default_auto_type_sequence: String::new(),
            enable_auto_type: None,
            enable_searching: None,
            last_top_visible_entry: None,
            custom_data: Vec::new(),
            entries: Vec::new(),
            groups: Vec::new(),
        }
    }

    pub fn find_group(&self, target: &[u8; 16]) -> Option<&Group> {
        if &self.uuid == target {
            return Some(self);
        }
        for g in &self.groups {
            if let Some(found) = g.find_group(target) {
                return Some(found);
            }
        }
        None
    }

    pub fn find_group_mut(&mut self, target: &[u8; 16]) -> Option<&mut Group> {
        if &self.uuid == target {
            return Some(self);
        }
        for g in &mut self.groups {
            if let Some(found) = g.find_group_mut(target) {
                return Some(found);
            }
        }
        None
    }

    pub fn find_entry_mut(&mut self, target: &[u8; 16]) -> Option<&mut Entry> {
        for e in &mut self.entries {
            if &e.uuid == target {
                return Some(e);
            }
        }
        for g in &mut self.groups {
            if let Some(found) = g.find_entry_mut(target) {
                return Some(found);
            }
        }
        None
    }

    pub fn remove_entry(&mut self, target: &[u8; 16]) -> Option<Entry> {
        if let Some(pos) = self.entries.iter().position(|e| &e.uuid == target) {
            return Some(self.entries.remove(pos));
        }
        for g in &mut self.groups {
            if let Some(found) = g.remove_entry(target) {
                return Some(found);
            }
        }
        None
    }

    pub fn remove_group(&mut self, target: &[u8; 16]) -> Option<Group> {
        if let Some(pos) = self.groups.iter().position(|g| &g.uuid == target) {
            return Some(self.groups.remove(pos));
        }
        for g in &mut self.groups {
            if let Some(found) = g.remove_group(target) {
                return Some(found);
            }
        }
        None
    }

    pub fn entry_count(&self) -> usize {
        self.entries.len() + self.groups.iter().map(Group::entry_count).sum::<usize>()
    }
}

#[derive(Clone, Debug)]
pub struct HeaderAttachment {
    pub flags: u8,
    pub data: Vec<u8>,
}

#[derive(Clone, Debug)]
pub struct Database {
    pub version_major: u16,
    pub version_minor: u16,
    pub cipher: OuterCipher,
    pub compression: u8,
    pub kdf: Kdf,
    pub master_seed: Vec<u8>,
    pub transform_seed: Vec<u8>,
    pub transform_rounds: u64,
    pub encryption_iv: Vec<u8>,
    pub protected_stream_key: Vec<u8>,
    pub stream_start_bytes: Vec<u8>,
    pub inner_random_stream: InnerCipherKind,
    pub inner_stream_key: Vec<u8>,
    pub header_attachments: Vec<HeaderAttachment>,
    pub attachments: Vec<Vec<u8>>,
    pub meta: Meta,
    pub root: Group,
    pub deleted_objects: Vec<([u8; 16], String)>,
    pub public_custom_data: crate::core::variant::VariantDict,
}

impl Database {
    pub fn new(name: &str, kdf: Kdf, cipher: OuterCipher) -> Self {
        let mut meta = Meta {
            generator: "Gardecrin".into(),
            database_name: name.into(),
            maintenance_history_days: 365,
            recycle_bin_enabled: true,
            recycle_bin_uuid: Some(*uuid::Uuid::new_v4().as_bytes()),
            history_max_items: 10,
            history_max_size: 6 * 1024 * 1024,
            ..Default::default()
        };
        meta.master_key_changed = chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true);
        let mut root = Group::new("Root");
        let mut bin = Group::new("Recycle Bin");
        bin.uuid = meta.recycle_bin_uuid.unwrap();
        root.groups.push(bin);
        Self {
            version_major: 4,
            version_minor: 1,
            cipher,
            compression: 1,
            kdf,
            master_seed: Vec::new(),
            transform_seed: Vec::new(),
            transform_rounds: 0,
            encryption_iv: Vec::new(),
            protected_stream_key: Vec::new(),
            stream_start_bytes: Vec::new(),
            inner_random_stream: InnerCipherKind::ChaCha20,
            inner_stream_key: Vec::new(),
            header_attachments: Vec::new(),
            attachments: Vec::new(),
            meta,
            root,
            deleted_objects: Vec::new(),
            public_custom_data: crate::core::variant::VariantDict::new(),
        }
    }

    pub fn is_kdbx4(&self) -> bool {
        self.version_major >= 4
    }

    pub fn recycle_bin_uuid(&self) -> Option<[u8; 16]> {
        self.meta.recycle_bin_uuid
    }
}
