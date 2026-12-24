use base64::{engine::general_purpose::STANDARD as B64, Engine as _};
use quick_xml::events::Event;
use quick_xml::Reader;

use crate::core::crypto::ProtectedStream;
use crate::core::model::*;

#[derive(Clone, Debug, Default)]
pub struct XmlNode {
    pub name: String,
    pub attrs: Vec<(String, String)>,
    pub text: String,
    pub children: Vec<XmlNode>,
}

impl XmlNode {
    fn child(&self, name: &str) -> Option<&XmlNode> {
        self.children.iter().find(|c| c.name == name)
    }

    fn children<'a>(&'a self, name: &'a str) -> impl Iterator<Item = &'a XmlNode> {
        self.children.iter().filter(move |c| c.name == name)
    }

    fn text_of(&self, name: &str) -> String {
        self.child(name).map(|n| n.text.clone()).unwrap_or_default()
    }

    fn bool_of(&self, name: &str, default: bool) -> bool {
        match self.child(name).map(|n| n.text.as_str()) {
            Some("True" | "true" | "1") => true,
            Some("False" | "false" | "0") => false,
            _ => default,
        }
    }

    fn attr(&self, name: &str) -> Option<&str> {
        self.attrs.iter().find(|(k, _)| k == name).map(|(_, v)| v.as_str())
    }
}

pub fn parse_document(xml: &str) -> Result<XmlNode, String> {
    let mut reader = Reader::from_str(xml);
    reader.config_mut().trim_text(false);
    let mut stack: Vec<XmlNode> = Vec::new();
    let mut root: Option<XmlNode> = None;
    loop {
        match reader.read_event() {
            Ok(Event::Start(e)) => {
                let name = String::from_utf8_lossy(e.name().as_ref()).into_owned();
                let attrs = e
                    .attributes()
                    .filter_map(Result::ok)
                    .map(|a| {
                        (
                            String::from_utf8_lossy(a.key.as_ref()).into_owned(),
                            String::from_utf8_lossy(&a.value).into_owned(),
                        )
                    })
                    .collect();
                stack.push(XmlNode { name, attrs, ..Default::default() });
            }
            Ok(Event::Empty(e)) => {
                let name = String::from_utf8_lossy(e.name().as_ref()).into_owned();
                let attrs = e
                    .attributes()
                    .filter_map(Result::ok)
                    .map(|a| {
                        (
                            String::from_utf8_lossy(a.key.as_ref()).into_owned(),
                            String::from_utf8_lossy(&a.value).into_owned(),
                        )
                    })
                    .collect();
                let node = XmlNode { name, attrs, ..Default::default() };
                if let Some(parent) = stack.last_mut() {
                    parent.children.push(node);
                } else {
                    root = Some(node);
                }
            }
            Ok(Event::Text(e)) => {
                let text = e.unescape().map_err(|e| e.to_string())?.into_owned();
                if let Some(node) = stack.last_mut() {
                    node.text.push_str(&text);
                }
            }
            Ok(Event::CData(e)) => {
                if let Some(node) = stack.last_mut() {
                    node.text.push_str(&String::from_utf8_lossy(&e));
                }
            }
            Ok(Event::End(_)) => {
                let node = stack.pop().ok_or("unbalanced XML")?;
                if let Some(parent) = stack.last_mut() {
                    parent.children.push(node);
                } else {
                    root = Some(node);
                }
            }
            Ok(Event::Eof) => break,
            Err(e) => return Err(format!("XML parse error: {e}")),
            _ => {}
        }
    }
    root.ok_or_else(|| "empty XML document".into())
}

fn parse_uuid(text: &str) -> Option<[u8; 16]> {
    let raw = B64.decode(text.trim()).ok()?;
    raw.try_into().ok()
}

fn uuid_str(u: &[u8; 16]) -> String {
    B64.encode(u)
}

fn parse_bool_opt(text: &str) -> Option<bool> {
    match text {
        "True" | "true" | "1" => Some(true),
        "False" | "false" | "0" => Some(false),
        _ => None,
    }
}

fn parse_times(node: &XmlNode) -> Times {
    Times {
        created: node.text_of("Created"),
        modified: node.text_of("LastModificationTime"),
        accessed: node.text_of("LastAccessTime"),
        expires: node.text_of("Expires"),
        expiry: node.text_of("ExpiryTime"),
        usage_count: node.text_of("UsageCount").parse().unwrap_or(0),
    }
}

fn decode_protected(text: &str, stream: &mut ProtectedStream) -> String {
    let mut bytes = match B64.decode(text.trim()) {
        Ok(v) => v,
        Err(_) => return text.to_string(),
    };
    stream.xor(&mut bytes);
    String::from_utf8_lossy(&bytes).into_owned()
}

fn decode_attachment(text: &str) -> Vec<u8> {
    B64.decode(text.trim()).unwrap_or_default()
}

fn parse_entry(node: &XmlNode, stream: &mut ProtectedStream) -> Entry {
    let mut entry = Entry {
        uuid: node.child("UUID").and_then(|n| parse_uuid(&n.text)).unwrap_or(*uuid::Uuid::new_v4().as_bytes()),
        icon_id: node.text_of("IconID").parse().unwrap_or(0),
        custom_icon_uuid: node.child("CustomIconUUID").and_then(|n| parse_uuid(&n.text)),
        foreground: node.text_of("ForegroundColor"),
        background: node.text_of("BackgroundColor"),
        override_url: node.text_of("OverrideURL"),
        tags: node.text_of("Tags"),
        times: node.child("Times").map(parse_times).unwrap_or_default(),
        fields: Vec::new(),
        attachments: Vec::new(),
        auto_type: AutoType::default(),
        history: Vec::new(),
    };
    for s in node.children("String") {
        let key = s.text_of("Key");
        let value_node = match s.child("Value") {
            Some(v) => v,
            None => continue,
        };
        let protected = value_node.attr("Protected") == Some("True");
        let text = if protected {
            decode_protected(&value_node.text, stream)
        } else {
            value_node.text.clone()
        };
        entry.fields.push((key, Value { text, protected }));
    }
    for b in node.children("Binary") {
        let name = b.text_of("Key");
        let value = match b.child("Value") {
            Some(v) => v,
            None => continue,
        };
        if let Some(reference) = value.attr("Ref").and_then(|r| r.parse().ok()) {
            entry.attachments.push(Attachment {
                name,
                reference,
                data: Vec::new(),
            });
        } else {
            entry.attachments.push(Attachment {
                name,
                reference: usize::MAX,
                data: decode_attachment(&value.text),
            });
        }
    }
    if let Some(at) = node.child("AutoType") {
        entry.auto_type = AutoType {
            enabled: at.bool_of("Enabled", false),
            data_transfer_obfuscation: at.text_of("DataTransferObfuscation").parse::<u32>().unwrap_or(0) > 0,
            default_sequence: at.text_of("DefaultSequence"),
            sequences: at
                .children("Association")
                .map(|a| (a.text_of("Window"), a.text_of("KeystrokeSequence")))
                .collect(),
        };
    }
    if let Some(history) = node.child("History") {
        entry.history = history.children("Entry").map(|e| parse_entry(e, stream)).collect();
    }
    entry
}

fn parse_group(node: &XmlNode, stream: &mut ProtectedStream) -> Group {
    let mut group = Group {
        uuid: node.child("UUID").and_then(|n| parse_uuid(&n.text)).unwrap_or(*uuid::Uuid::new_v4().as_bytes()),
        name: node.text_of("Name"),
        icon_id: node.text_of("IconID").parse().unwrap_or(48),
        custom_icon_uuid: node.child("CustomIconUUID").and_then(|n| parse_uuid(&n.text)),
        notes: node.text_of("Notes"),
        times: node.child("Times").map(parse_times).unwrap_or_default(),
        is_expanded: node.bool_of("IsExpanded", true),
        default_auto_type_sequence: node.text_of("DefaultAutoTypeSequence"),
        enable_auto_type: node.child("EnableAutoType").and_then(|n| parse_bool_opt(&n.text)),
        enable_searching: node.child("EnableSearching").and_then(|n| parse_bool_opt(&n.text)),
        last_top_visible_entry: node.child("LastTopVisibleEntry").and_then(|n| parse_uuid(&n.text)),
        custom_data: Vec::new(),
        entries: Vec::new(),
        groups: Vec::new(),
    };
    if let Some(cd) = node.child("CustomData") {
        group.custom_data = cd
            .children("Item")
            .map(|i| (i.text_of("Key"), i.text_of("Value")))
            .collect();
    }
    group.entries = node.children("Entry").map(|e| parse_entry(e, stream)).collect();
    group.groups = node.children("Group").map(|g| parse_group(g, stream)).collect();
    group
}

pub fn parse_database(xml: &str, stream: &mut ProtectedStream) -> Result<(Meta, Group, Vec<([u8; 16], String)>, Vec<(String, Vec<u8>)>), String> {
    let doc = parse_document(xml)?;
    if doc.name != "KeePassFile" {
        return Err(format!("unexpected root element: {}", doc.name));
    }
    let mut meta = Meta::default();
    if let Some(m) = doc.child("Meta") {
        meta.generator = m.text_of("Generator");
        meta.database_name = m.text_of("DatabaseName");
        meta.database_description = m.text_of("DatabaseDescription");
        meta.default_user_name = m.text_of("DefaultUserName");
        meta.maintenance_history_days = m.text_of("MaintenanceHistoryDays").parse().unwrap_or(365);
        meta.color = m.text_of("Color");
        meta.master_key_changed = m.text_of("MasterKeyChanged");
        meta.master_key_change_rec = m.text_of("MasterKeyChangeRec").parse().unwrap_or(-1);
        meta.master_key_change_force = m.text_of("MasterKeyChangeForce").parse().unwrap_or(-1);
        if let Some(mp) = m.child("MemoryProtection") {
            meta.protect_title = mp.bool_of("ProtectTitle", false);
            meta.protect_user_name = mp.bool_of("ProtectUserName", false);
            meta.protect_password = mp.bool_of("ProtectPassword", true);
            meta.protect_url = mp.bool_of("ProtectURL", false);
            meta.protect_notes = mp.bool_of("ProtectNotes", false);
        }
        meta.recycle_bin_enabled = m.bool_of("RecycleBinEnabled", true);
        meta.recycle_bin_uuid = m.child("RecycleBinUUID").and_then(|n| parse_uuid(&n.text));
        meta.recycle_bin_changed = m.text_of("RecycleBinChanged");
        meta.entry_templates_group_uuid = m.child("EntryTemplatesGroup").and_then(|n| parse_uuid(&n.text));
        meta.last_selected_group = m.child("LastSelectedGroup").and_then(|n| parse_uuid(&n.text));
        meta.last_top_visible_group = m.child("LastTopVisibleGroup").and_then(|n| parse_uuid(&n.text));
        meta.history_max_items = m.text_of("HistoryMaxItems").parse().unwrap_or(10);
        meta.history_max_size = m.text_of("HistoryMaxSize").parse().unwrap_or(6 * 1024 * 1024);
        if let Some(cd) = m.child("CustomData") {
            meta.custom_data = cd.children("Item").map(|i| (i.text_of("Key"), i.text_of("Value"))).collect();
        }
        if let Some(icons) = m.child("CustomIcons") {
            meta.custom_icons = icons
                .children("Icon")
                .filter_map(|i| {
                    Some(CustomIcon {
                        uuid: parse_uuid(&i.text_of("UUID"))?,
                        data: decode_attachment(&i.text_of("Data")),
                    })
                })
                .collect();
        }
        if let Some(binaries) = m.child("Binaries") {
            meta.meta_binaries = binaries
                .children("Binary")
                .map(|b| {
                    // KDBX3: <Binary ID="0" Compressed="True">base64</Binary>
                    // (older/alternative files may wrap the payload in <Value>).
                    let id = b.attr("ID").unwrap_or("").to_string();
                    let compressed = b.attr("Compressed").map(|v| v.eq_ignore_ascii_case("true")).unwrap_or(false);
                    let raw = b
                        .child("Value")
                        .map(|v| decode_attachment(&v.text))
                        .unwrap_or_else(|| decode_attachment(&b.text));
                    let data = if compressed {
                        use std::io::Read;
                        let mut out = Vec::new();
                        flate2::read::GzDecoder::new(raw.as_slice())
                            .read_to_end(&mut out)
                            .map(|_| out)
                            .unwrap_or_default()
                    } else {
                        raw
                    };
                    let key = if id.is_empty() { b.text_of("Key") } else { id };
                    (key, data)
                })
                .collect();
        }
    }
    let root_node = doc.child("Root").ok_or("missing Root element")?;
    let root = root_node
        .child("Group")
        .map(|g| parse_group(g, stream))
        .ok_or("missing root Group")?;
    let deleted = root_node
        .child("DeletedObjects")
        .map(|d| {
            d.children("DeletedObject")
                .filter_map(|o| Some((parse_uuid(&o.text_of("UUID"))?, o.text_of("DeletionTime"))))
                .collect()
        })
        .unwrap_or_default();
    Ok((meta, root, deleted, Vec::new()))
}

fn esc(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        let code = c as u32;
        // XML 1.0 forbids most control characters; emitting them verbatim
        // produces a file neither we nor KeePass can parse.
        if code < 0x20 && c != '\t' && c != '\n' && c != '\r' {
            continue;
        }
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&apos;"),
            _ => out.push(c),
        }
    }
    out
}

fn tag(out: &mut String, name: &str, value: &str) {
    out.push_str(&format!("<{name}>{}</{name}>", esc(value)));
}

fn bool_tag(out: &mut String, name: &str, value: bool) {
    tag(out, name, if value { "True" } else { "False" });
}

fn optional_bool_tag(out: &mut String, name: &str, value: Option<bool>) {
    if let Some(v) = value {
        bool_tag(out, name, v);
    }
}

fn uuid_tag(out: &mut String, name: &str, value: &Option<[u8; 16]>) {
    if let Some(u) = value {
        tag(out, name, &uuid_str(u));
    }
}

fn times_tag(out: &mut String, t: &Times) {
    let fallback = chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true);
    let value = |text: &str| if text.trim().is_empty() { fallback.clone() } else { text.to_string() };
    out.push_str("<Times>");
    tag(out, "Created", &value(&t.created));
    tag(out, "LastModificationTime", &value(&t.modified));
    tag(out, "LastAccessTime", &value(&t.accessed));
    tag(out, "Expires", if t.expires.trim().is_empty() { "False" } else { &t.expires });
    tag(out, "ExpiryTime", &value(&t.expiry));
    tag(out, "UsageCount", &t.usage_count.to_string());
    out.push_str("</Times>");
}

fn protected_value(out: &mut String, value: &Value, stream: &mut ProtectedStream) {
    if value.protected {
        let mut bytes = value.text.as_bytes().to_vec();
        stream.xor(&mut bytes);
        out.push_str(&format!("<Value Protected=\"True\">{}</Value>", B64.encode(bytes)));
    } else {
        tag(out, "Value", &value.text);
    }
}

fn dump_entry(out: &mut String, entry: &Entry, stream: &mut ProtectedStream, kdbx4: bool, binaries: &[Vec<u8>]) {
    out.push_str("<Entry>");
    tag(out, "UUID", &uuid_str(&entry.uuid));
    tag(out, "IconID", &entry.icon_id.to_string());
    uuid_tag(out, "CustomIconUUID", &entry.custom_icon_uuid);
    tag(out, "ForegroundColor", &entry.foreground);
    tag(out, "BackgroundColor", &entry.background);
    tag(out, "OverrideURL", &entry.override_url);
    tag(out, "Tags", &entry.tags);
    times_tag(out, &entry.times);
    for (key, value) in &entry.fields {
        out.push_str("<String>");
        tag(out, "Key", key);
        protected_value(out, value, stream);
        out.push_str("</String>");
    }
    for att in &entry.attachments {
        out.push_str("<Binary>");
        tag(out, "Key", &att.name);
        if kdbx4 {
            out.push_str(&format!("<Value Ref=\"{}\"/>", att.reference));
        } else {
            let id = binaries.iter().position(|d| d == &att.data).unwrap_or(0);
            out.push_str(&format!("<Value Ref=\"{}\"/>", id));
        }
        out.push_str("</Binary>");
    }
    out.push_str("<AutoType>");
    bool_tag(out, "Enabled", entry.auto_type.enabled);
    tag(out, "DataTransferObfuscation", if entry.auto_type.data_transfer_obfuscation { "1" } else { "0" });
    tag(out, "DefaultSequence", &entry.auto_type.default_sequence);
    for (window, sequence) in &entry.auto_type.sequences {
        out.push_str("<Association>");
        tag(out, "Window", window);
        tag(out, "KeystrokeSequence", sequence);
        out.push_str("</Association>");
    }
    out.push_str("</AutoType>");
    if !entry.history.is_empty() {
        out.push_str("<History>");
        for h in &entry.history {
            dump_entry(out, h, stream, kdbx4, binaries);
        }
        out.push_str("</History>");
    }
    out.push_str("</Entry>");
}

fn collect_binaries(entry: &Entry, out: &mut Vec<Vec<u8>>) {
    for att in &entry.attachments {
        if !out.iter().any(|d| d == &att.data) {
            out.push(att.data.clone());
        }
    }
    for h in &entry.history {
        collect_binaries(h, out);
    }
}

fn collect_group_binaries(group: &Group, out: &mut Vec<Vec<u8>>) {
    for e in &group.entries {
        collect_binaries(e, out);
    }
    for g in &group.groups {
        collect_group_binaries(g, out);
    }
}

fn dump_group(out: &mut String, group: &Group, stream: &mut ProtectedStream, kdbx4: bool, binaries: &[Vec<u8>]) {
    out.push_str("<Group>");
    tag(out, "UUID", &uuid_str(&group.uuid));
    tag(out, "Name", &group.name);
    tag(out, "IconID", &group.icon_id.to_string());
    uuid_tag(out, "CustomIconUUID", &group.custom_icon_uuid);
    tag(out, "Notes", &group.notes);
    times_tag(out, &group.times);
    bool_tag(out, "IsExpanded", group.is_expanded);
    tag(out, "DefaultAutoTypeSequence", &group.default_auto_type_sequence);
    optional_bool_tag(out, "EnableAutoType", group.enable_auto_type);
    optional_bool_tag(out, "EnableSearching", group.enable_searching);
    uuid_tag(out, "LastTopVisibleEntry", &group.last_top_visible_entry);
    if !group.custom_data.is_empty() {
        out.push_str("<CustomData>");
        for (k, v) in &group.custom_data {
            out.push_str("<Item>");
            tag(out, "Key", k);
            tag(out, "Value", v);
            out.push_str("</Item>");
        }
        out.push_str("</CustomData>");
    }
    for e in &group.entries {
        dump_entry(out, e, stream, kdbx4, binaries);
    }
    for g in &group.groups {
        dump_group(out, g, stream, kdbx4, binaries);
    }
    out.push_str("</Group>");
}

fn dump_custom_data(out: &mut String, data: &[(String, String)]) {
    out.push_str("<CustomData>");
    for (k, v) in data {
        out.push_str("<Item>");
        tag(out, "Key", k);
        tag(out, "Value", v);
        out.push_str("</Item>");
    }
    out.push_str("</CustomData>");
}

pub fn dump_database(db: &Database, stream: &mut ProtectedStream) -> String {
    let kdbx4 = db.is_kdbx4();
    let mut binaries = Vec::new();
    if !kdbx4 {
        collect_group_binaries(&db.root, &mut binaries);
    }
    let mut out = String::from("<?xml version=\"1.0\" encoding=\"utf-8\" standalone=\"yes\"?>\n<KeePassFile>");
    out.push_str("<Meta>");
    tag(&mut out, "Generator", &db.meta.generator);
    tag(&mut out, "DatabaseName", &db.meta.database_name);
    tag(&mut out, "DatabaseNameChanged", &db.meta.master_key_changed);
    tag(&mut out, "DatabaseDescription", &db.meta.database_description);
    tag(&mut out, "DatabaseDescriptionChanged", &db.meta.master_key_changed);
    tag(&mut out, "DefaultUserName", &db.meta.default_user_name);
    tag(&mut out, "DefaultUserNameChanged", &db.meta.master_key_changed);
    tag(&mut out, "MaintenanceHistoryDays", &db.meta.maintenance_history_days.to_string());
    tag(&mut out, "Color", &db.meta.color);
    tag(&mut out, "MasterKeyChanged", &db.meta.master_key_changed);
    tag(&mut out, "MasterKeyChangeRec", &db.meta.master_key_change_rec.to_string());
    tag(&mut out, "MasterKeyChangeForce", &db.meta.master_key_change_force.to_string());
    out.push_str("<MemoryProtection>");
    bool_tag(&mut out, "ProtectTitle", db.meta.protect_title);
    bool_tag(&mut out, "ProtectUserName", db.meta.protect_user_name);
    bool_tag(&mut out, "ProtectPassword", db.meta.protect_password);
    bool_tag(&mut out, "ProtectURL", db.meta.protect_url);
    bool_tag(&mut out, "ProtectNotes", db.meta.protect_notes);
    out.push_str("</MemoryProtection>");
    if !db.meta.custom_icons.is_empty() {
        out.push_str("<CustomIcons>");
        for icon in &db.meta.custom_icons {
            out.push_str("<Icon>");
            tag(&mut out, "UUID", &uuid_str(&icon.uuid));
            tag(&mut out, "Data", &B64.encode(&icon.data));
            out.push_str("</Icon>");
        }
        out.push_str("</CustomIcons>");
    }
    bool_tag(&mut out, "RecycleBinEnabled", db.meta.recycle_bin_enabled);
    uuid_tag(&mut out, "RecycleBinUUID", &db.meta.recycle_bin_uuid);
    tag(&mut out, "RecycleBinChanged", &db.meta.master_key_changed);
    uuid_tag(&mut out, "EntryTemplatesGroup", &db.meta.entry_templates_group_uuid);
    uuid_tag(&mut out, "LastSelectedGroup", &db.meta.last_selected_group);
    uuid_tag(&mut out, "LastTopVisibleGroup", &db.meta.last_top_visible_group);
    tag(&mut out, "HistoryMaxItems", &db.meta.history_max_items.to_string());
    tag(&mut out, "HistoryMaxSize", &db.meta.history_max_size.to_string());
    if !kdbx4 && !binaries.is_empty() {
        out.push_str("<Binaries>");
        for (id, data) in binaries.iter().enumerate() {
            out.push_str(&format!("<Binary ID=\"{}\" Compressed=\"False\">{}</Binary>", id, B64.encode(data)));
        }
        out.push_str("</Binaries>");
    }
    dump_custom_data(&mut out, &db.meta.custom_data);
    out.push_str("</Meta>");
    out.push_str("<Root>");
    dump_group(&mut out, &db.root, stream, kdbx4, &binaries);
    out.push_str("<DeletedObjects>");
    for (uuid, time) in &db.deleted_objects {
        out.push_str("<DeletedObject>");
        tag(&mut out, "UUID", &uuid_str(uuid));
        tag(&mut out, "DeletionTime", time);
        out.push_str("</DeletedObject>");
    }
    out.push_str("</DeletedObjects>");
    out.push_str("</Root></KeePassFile>");
    out
}

pub fn to_xml_node(node: &XmlNode) -> String {
    format!("{}: {} children", node.name, node.children.len())
}
