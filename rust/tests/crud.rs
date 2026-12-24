use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

use rust_lib_gardecrin::api;
use rust_lib_gardecrin::core::crypto::OuterCipher;
use rust_lib_gardecrin::core::format;
use rust_lib_gardecrin::core::model::Database;

fn temp_kdbx() -> PathBuf {
    use std::sync::atomic::{AtomicU64, Ordering};
    static COUNTER: AtomicU64 = AtomicU64::new(0);
    let nanos = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
    let seq = COUNTER.fetch_add(1, Ordering::Relaxed);
    std::env::temp_dir().join(format!(
        "gardecrin-crud-{}-{}-{}.kdbx",
        std::process::id(),
        nanos,
        seq
    ))
}

fn create() -> (String, PathBuf) {
    let path = temp_kdbx();
    let info = api::create_database(api::CreateRequest {
        path: path.to_string_lossy().into_owned(),
        password: "pw".into(),
        keyfile_path: None,
        name: "CRUD".into(),
        kdf: "AES-KDF".into(),
        cipher: "AES-256-CBC".into(),
        memory_mb: 16,
        iterations: 6000,
    })
    .unwrap();
    (info.id, path)
}

fn group_uuid(id: &str) -> String {
    api::list_groups(id.to_string()).unwrap()[0].uuid.clone()
}

fn new_detail(title: &str) -> api::EntryDetail {
    api::EntryDetail {
        uuid: String::new(),
        group_uuid: String::new(),
        icon_id: 0,
        tags: String::new(),
        fields: vec![
            api::FieldDto { key: "Title".into(), value: title.into(), protected: false },
            api::FieldDto { key: "UserName".into(), value: "alice".into(), protected: false },
            api::FieldDto { key: "Password".into(), value: "secret".into(), protected: true },
        ],
        attachments: vec![],
        created: String::new(),
        modified: String::new(),
        history_count: 0,
        has_totp: false,
        expires: false,
        expiry: String::new(),
        custom_icon_uuid: String::new(),
    }
}

fn value<'a>(detail: &'a api::EntryDetail, key: &str) -> &'a str {
    detail.fields.iter().find(|f| f.key == key).map(|f| f.value.as_str()).unwrap_or("")
}

#[test]
fn keeshare_group_export_import() {
    let (id, path) = create();
    let g = group_uuid(&id);
    api::create_entry(id.clone(), g.clone(), new_detail("SharedEntry")).unwrap();
    let share = std::env::temp_dir().join(format!("gardecrin-share-{}-{}.kdbx", std::process::id(), std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos()));
    api::export_group(id.clone(), g, share.to_string_lossy().into_owned(), "sharepw".into()).unwrap();
    let before = api::list_entries(id.clone(), None, String::new()).unwrap().len();
    let imported = api::import_group(id.clone(), share.to_string_lossy().into_owned(), "sharepw".into(), None).unwrap();
    assert!(!imported.is_empty());
    let after = api::list_entries(id.clone(), None, String::new()).unwrap().len();
    assert!(after > before, "import should add entries");
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
    let _ = std::fs::remove_file(&share);
}

#[test]
fn extra_key_participates_in_crypto() {
    use rust_lib_gardecrin::core::format;
    let db = rust_lib_gardecrin::core::model::Database::new(
        "YubiTest",
        rust_lib_gardecrin::core::model::Kdf::Aes { seed: vec![9u8; 32], rounds: 6000 },
        rust_lib_gardecrin::core::crypto::OuterCipher::Aes256Cbc,
    );
    let key = vec![0xABu8; 32];
    let bytes = format::save_with_extra(&db, "pw", None, Some(&key)).unwrap();
    assert!(format::open(&bytes, "pw", None).is_err(), "extra key must be required");
    let opened = format::open_with_extra(&bytes, "pw", None, Some(&key)).unwrap();
    assert_eq!(opened.meta.database_name, "YubiTest");
}

#[test]
fn ssh_key_detection_and_fingerprint() {
    use ssh_key::{PrivateKey, Algorithm, LineEnding};
    use ssh_key::rand_core::OsRng;
    let key = PrivateKey::random(&mut OsRng, Algorithm::Ed25519).unwrap();
    let pem = key.to_openssh(LineEnding::LF).unwrap().to_string();
    assert!(rust_lib_gardecrin::core::ssh_agent::looks_like_private_key("id_ed25519", pem.as_bytes()));
    let (fp, blob) = rust_lib_gardecrin::core::ssh_agent::identity_info(pem.as_bytes()).unwrap();
    assert!(fp.starts_with("SHA256:"));
    assert!(!blob.is_empty());
}

#[test]
fn custom_icon_roundtrip() {
    let (id, path) = create();
    let g = group_uuid(&id);
    let uuid = api::create_entry(id.clone(), g, new_detail("IconTest")).unwrap();
    let icon_uuid = api::add_custom_icon(id.clone(), vec![0x89, 0x50, 0x4e, 0x47]).unwrap();
    assert!(!icon_uuid.is_empty());
    let icons = api::list_custom_icons(id.clone()).unwrap();
    assert_eq!(icons.len(), 1);
    assert_eq!(icons[0].uuid, icon_uuid);
    api::set_entry_icon(id.clone(), uuid.clone(), Some(5), Some(icon_uuid.clone())).unwrap();
    let detail = api::get_entry(id.clone(), uuid).unwrap();
    assert_eq!(detail.icon_id, 5);
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn advanced_search_scopes() {
    let (id, path) = create();
    let g = group_uuid(&id);
    let mut a = new_detail("Alpha");
    a.fields[1].value = "alice".into();
    a.fields.push(api::FieldDto { key: "URL".into(), value: "https://alpha.example".into(), protected: false });
    a.tags = "work,urgent".into();
    api::create_entry(id.clone(), g.clone(), a).unwrap();
    let mut b = new_detail("Beta");
    b.fields[1].value = "bob".into();
    b.fields.push(api::FieldDto { key: "URL".into(), value: "https://beta.example".into(), protected: false });
    b.tags = "personal".into();
    api::create_entry(id.clone(), g, b).unwrap();

    let titles = api::list_entries(id.clone(), None, "title:alpha".into()).unwrap();
    assert_eq!(titles.len(), 1);
    assert_eq!(titles[0].title, "Alpha");
    let users = api::list_entries(id.clone(), None, "user:bob".into()).unwrap();
    assert_eq!(users.len(), 1);
    assert_eq!(users[0].title, "Beta");
    let tags = api::list_entries(id.clone(), None, "tag:urgent".into()).unwrap();
    assert_eq!(tags.len(), 1);
    assert_eq!(tags[0].title, "Alpha");
    let and = api::list_entries(id.clone(), None, "user:alice title:alpha".into()).unwrap();
    assert_eq!(and.len(), 1);
    let none = api::list_entries(id.clone(), None, "user:alice title:beta".into()).unwrap();
    assert!(none.is_empty());
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn field_references_resolve() {
    let (id, path) = create();
    let g = group_uuid(&id);
    let mut detail = new_detail("RefTest");
    detail.fields.push(api::FieldDto {
        key: "Login".into(), value: "ref-user:{REF:U}|ref-pass:{REF:P}".into(), protected: false,
    });
    let uuid = api::create_entry(id.clone(), g, detail).unwrap();
    let loaded = api::get_entry(id.clone(), uuid).unwrap();
    let login = loaded.fields.iter().find(|f| f.key == "Login").unwrap().value.as_str();
    assert_eq!(login, "ref-user:alice|ref-pass:secret");
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn health_report_detects_weak_and_reused() {
    let (id, path) = create();
    let g = group_uuid(&id);
    let mut a = new_detail("Weak");
    a.fields[2].value = "123".into();
    api::create_entry(id.clone(), g.clone(), a).unwrap();
    let mut b = new_detail("AlsoWeak");
    b.fields[2].value = "123".into();
    api::create_entry(id.clone(), g.clone(), b).unwrap();
    api::create_entry(id.clone(), g, new_detail("Strong9!X")).unwrap();
    let report = api::health_report(id.clone()).unwrap();
    assert_eq!(report.total_entries, 3);
    assert!(report.weak >= 2, "short numeric passwords should be weak");
    assert_eq!(report.reused, 2, "same password used twice");
    assert!(report.issues.iter().any(|i| i.kind == "reused"));
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn csv_import_and_html_export() {
    let (id, path) = create();
    let csv_path = std::env::temp_dir().join(format!("gardecrin-import-{}-{}.csv", std::process::id(), std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos()));
    std::fs::write(&csv_path, "Group,Title,UserName,Password,URL,Notes\nWork,Example,alice,s3cret,https://example.com,\"a,b note\"\n Personal,Second,bob,pw2,,note2\n").unwrap();
    let count = api::import_csv(id.clone(), csv_path.to_string_lossy().into_owned(), None).unwrap();
    assert_eq!(count, 2);
    let rows = api::list_entries(id.clone(), None, String::new()).unwrap();
    assert!(rows.iter().any(|r| r.title == "Example" && r.username == "alice"));
    assert!(rows.iter().any(|r| r.title == "Second"));
    let html = api::export_html(id.clone()).unwrap();
    assert!(html.contains("<table>") && html.contains("Example"));
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
    let _ = std::fs::remove_file(&csv_path);
}

#[test]
fn recycle_bin_roundtrip() {
    let (id, path) = create();
    let g = group_uuid(&id);
    let uuid = api::create_entry(id.clone(), g.clone(), new_detail("Trash me")).unwrap();
    api::delete_entry(id.clone(), uuid.clone(), true).unwrap();
    let bin = api::list_recycle_bin(id.clone()).unwrap();
    assert_eq!(bin.len(), 1);
    assert_eq!(bin[0].title, "Trash me");

    api::restore_from_recycle(id.clone(), uuid.clone(), g).unwrap();
    assert!(api::list_recycle_bin(id.clone()).unwrap().is_empty());
    assert!(api::get_entry(id.clone(), uuid).is_ok());

    api::delete_entry(id.clone(), api::list_entries(id.clone(), None, String::new()).unwrap()[0].uuid.clone(), true).unwrap();
    api::empty_recycle_bin(id.clone()).unwrap();
    assert!(api::list_recycle_bin(id.clone()).unwrap().is_empty());
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn history_restore_keeps_current_state() {
    let (id, path) = create();
    let g = group_uuid(&id);
    let uuid = api::create_entry(id.clone(), g, new_detail("original")).unwrap();
    let mut edited = new_detail("edited");
    edited.uuid = uuid.clone();
    api::update_entry(id.clone(), edited).unwrap();

    let history = api::get_entry_history(id.clone(), uuid.clone()).unwrap();
    assert_eq!(history.len(), 1, "editing should push one snapshot");
    assert_eq!(value(&history[0], "Title"), "original");

    api::restore_history(id.clone(), uuid.clone(), 0).unwrap();
    let current = api::get_entry(id.clone(), uuid).unwrap();
    assert_eq!(value(&current, "Title"), "original");
    let after = api::get_entry_history(id.clone(), current.uuid).unwrap();
    assert!(after.iter().any(|d| value(d, "Title") == "edited"), "pre-restore state must be preserved");
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn entry_crud_and_group_rename_delete() {
    let (id, path) = create();
    let g1 = group_uuid(&id);
    let g2 = api::create_group(id.clone(), g1.clone(), "Second".into()).unwrap();

    let uuid = api::create_entry(id.clone(), g1.clone(), new_detail("First")).unwrap();
    api::move_entry(id.clone(), uuid.clone(), g2.clone()).unwrap();
    let moved = api::get_entry(id.clone(), uuid.clone()).unwrap();
    assert_eq!(moved.group_uuid, g2);

    api::rename_group(id.clone(), g2.clone(), "Renamed".into()).unwrap();
    assert!(api::list_groups(id.clone()).unwrap().iter().any(|g| g.name == "Renamed"));

    api::delete_entry(id.clone(), uuid.clone(), false).unwrap();
    assert!(api::get_entry(id.clone(), uuid).is_err());

    api::delete_group(id.clone(), g2).unwrap();
    // Deleted groups move into the recycle bin and stay in the group tree.
    assert!(api::list_groups(id.clone()).is_ok());
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn attachment_roundtrip() {
    let (id, path) = create();
    let g = group_uuid(&id);
    let uuid = api::create_entry(id.clone(), g, new_detail("Attach")).unwrap();
    api::set_attachment(id.clone(), uuid.clone(), "note.txt".into(), b"hello".to_vec()).unwrap();
    assert_eq!(api::get_attachment(id.clone(), uuid.clone(), "note.txt".into()).unwrap(), b"hello");
    let detail = api::get_entry(id.clone(), uuid.clone()).unwrap();
    assert_eq!(detail.attachments.len(), 1);
    api::delete_attachment(id.clone(), uuid.clone(), "note.txt".into()).unwrap();
    assert!(api::get_attachment(id.clone(), uuid, "note.txt".into()).is_err());
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn invalid_destination_does_not_drop_entries() {
    let (id, path) = create();
    let g = group_uuid(&id);
    let missing = "00000000-0000-0000-0000-000000000000".to_string();
    let uuid = api::create_entry(id.clone(), g.clone(), new_detail("KeepMe")).unwrap();
    assert!(api::move_entry(id.clone(), uuid.clone(), missing.clone()).is_err());
    assert_eq!(api::list_entries(id.clone(), None, String::new()).unwrap().len(), 1);

    api::delete_entry(id.clone(), uuid.clone(), true).unwrap();
    assert!(api::restore_from_recycle(id.clone(), uuid.clone(), missing).is_err());
    let bin = api::list_recycle_bin(id.clone()).unwrap();
    assert_eq!(bin.len(), 1, "entry must stay in recycle bin on failed restore");
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn create_database_refuses_to_overwrite_existing_file() {
    let (id, path) = create();
    let err = api::create_database(api::CreateRequest {
        path: path.to_string_lossy().into_owned(),
        password: "pw".into(),
        keyfile_path: None,
        name: "Second".into(),
        kdf: "AES-KDF".into(),
        cipher: "AES-256-CBC".into(),
        memory_mb: 16,
        iterations: 6000,
    });
    assert!(err.is_err(), "creating over an existing vault must fail");
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn group_filter_does_not_include_sibling_groups() {
    let (id, path) = create();
    let root = group_uuid(&id);
    let a = api::create_group(id.clone(), root.clone(), "A".into()).unwrap();
    let b = api::create_group(id.clone(), root, "B".into()).unwrap();
    api::create_entry(id.clone(), a.clone(), new_detail("InA")).unwrap();
    api::create_entry(id.clone(), b.clone(), new_detail("InB")).unwrap();

    let in_a = api::list_entries(id.clone(), Some(a), String::new()).unwrap();
    assert_eq!(in_a.len(), 1);
    assert_eq!(in_a[0].title, "InA");
    let in_b = api::list_entries(id.clone(), Some(b), String::new()).unwrap();
    assert_eq!(in_b.len(), 1);
    assert_eq!(in_b[0].title, "InB");
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn cross_entry_references_resolve() {
    let (id, path) = create();
    let root = group_uuid(&id);
    let target = api::create_entry(id.clone(), root.clone(), new_detail("Target")).unwrap();
    let mut detail = new_detail("Referrer");
    detail.fields.push(api::FieldDto {
        key: "Login".into(),
        value: format!(
            "by-uuid:{{REF:U@I:{}}} by-title:{{REF:P@T:Target}}",
            target.replace('-', "")
        ),
        protected: false,
    });
    let referrer = api::create_entry(id.clone(), root, detail).unwrap();
    let loaded = api::get_entry(id.clone(), referrer).unwrap();
    let login = loaded.fields.iter().find(|f| f.key == "Login").unwrap().value.as_str();
    assert_eq!(login, "by-uuid:alice by-title:secret");
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn attachment_roundtrip_replace_delete_and_save() {
    let (id, path) = create();
    let g = group_uuid(&id);
    let a = api::create_entry(id.clone(), g.clone(), new_detail("A")).unwrap();
    let b = api::create_entry(id.clone(), g, new_detail("B")).unwrap();
    api::set_attachment(id.clone(), a.clone(), "one.txt".into(), b"first".to_vec()).unwrap();
    api::set_attachment(id.clone(), a.clone(), "two.txt".into(), b"second".to_vec()).unwrap();
    api::set_attachment(id.clone(), a.clone(), "one.txt".into(), b"replaced".to_vec()).unwrap();
    api::set_attachment(id.clone(), b.clone(), "other.bin".into(), vec![1, 2, 3]).unwrap();

    api::save_database(id.clone(), None).unwrap();
    api::close_database(id.clone()).unwrap();
    let info = api::open_database(api::OpenRequest {
        path: path.to_string_lossy().into_owned(),
        password: "pw".into(),
        keyfile_path: None,
    })
    .unwrap();
    let id = info.id;
    assert_eq!(api::get_attachment(id.clone(), a.clone(), "one.txt".into()).unwrap(), b"replaced");
    assert_eq!(api::get_attachment(id.clone(), a.clone(), "two.txt".into()).unwrap(), b"second");
    assert_eq!(api::get_attachment(id.clone(), b.clone(), "other.bin".into()).unwrap(), vec![1, 2, 3]);
    let detail = api::get_entry(id.clone(), a.clone()).unwrap();
    assert_eq!(detail.attachments.len(), 2, "same-name attachment must be replaced, not duplicated");

    api::delete_attachment(id.clone(), a.clone(), "two.txt".into()).unwrap();
    api::save_database(id.clone(), None).unwrap();
    api::close_database(id.clone()).unwrap();
    let info = api::open_database(api::OpenRequest {
        path: path.to_string_lossy().into_owned(),
        password: "pw".into(),
        keyfile_path: None,
    })
    .unwrap();
    assert_eq!(api::get_attachment(info.id.clone(), a, "one.txt".into()).unwrap(), b"replaced");
    assert_eq!(api::get_attachment(info.id.clone(), b, "other.bin".into()).unwrap(), vec![1, 2, 3]);
    api::close_database(info.id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn keeshare_export_ignores_source_keyfile_and_import_is_idempotent() {
    let (id, path) = create();
    let kf = std::env::temp_dir().join(format!("gardecrin-kf-{}-{}.key", std::process::id(), std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos()));
    api::create_keyfile(kf.to_string_lossy().into_owned()).unwrap();
    let kpath = temp_kdbx();
    let info = api::create_database(api::CreateRequest {
        path: kpath.to_string_lossy().into_owned(),
        password: "pw".into(),
        keyfile_path: Some(kf.to_string_lossy().into_owned()),
        name: "Keyed".into(),
        kdf: "AES-KDF".into(),
        cipher: "AES-256-CBC".into(),
        memory_mb: 16,
        iterations: 6000,
    }).unwrap();
    let keyed_id = info.id;
    // Use the non-keyfile vault as import target, export from keyed vault.
    let target_id = id.clone();
    api::close_database(keyed_id).unwrap();
    let info = api::open_database(api::OpenRequest {
        path: kpath.to_string_lossy().into_owned(),
        password: "pw".into(),
        keyfile_path: Some(kf.to_string_lossy().into_owned()),
    }).unwrap();
    let source_id = info.id;
    api::create_entry(source_id.clone(), group_uuid(&source_id), new_detail("Shared")).unwrap();
    let share = std::env::temp_dir().join(format!("gardecrin-share-keyed-{}-{}.kdbx", std::process::id(), std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos()));
    api::export_group(source_id.clone(), group_uuid(&source_id), share.to_string_lossy().into_owned(), "sharepw".into()).unwrap();
    api::import_group(target_id.clone(), share.to_string_lossy().into_owned(), "sharepw".into(), None).unwrap();
    let after_first = api::list_entries(target_id.clone(), None, String::new()).unwrap().len();
    assert_eq!(after_first, 1);
    api::import_group(target_id.clone(), share.to_string_lossy().into_owned(), "sharepw".into(), None).unwrap();
    let after_second = api::list_entries(target_id.clone(), None, String::new()).unwrap().len();
    assert_eq!(after_second, after_first, "re-import should merge, not duplicate");
    api::close_database(source_id).unwrap();
    api::close_database(target_id).unwrap();
    let _ = std::fs::remove_file(&path);
    let _ = std::fs::remove_file(&kpath);
    let _ = std::fs::remove_file(&kf);
    let _ = std::fs::remove_file(&share);
}

#[test]
fn merge_keeps_attachment_data_aligned() {
    let (target_id, target_path) = create();
    let (source_id, source_path) = create();
    let source_group = group_uuid(&source_id);
    let source_entry = api::create_entry(source_id.clone(), source_group.clone(), new_detail("FromSource")).unwrap();
    api::set_attachment(source_id.clone(), source_entry, "source.txt".into(), b"source-data".to_vec()).unwrap();
    api::save_database(source_id.clone(), None).unwrap();
    api::close_database(source_id).unwrap();

    let target_group = group_uuid(&target_id);
    let target_entry = api::create_entry(target_id.clone(), target_group, new_detail("InTarget")).unwrap();
    api::set_attachment(target_id.clone(), target_entry, "target.txt".into(), b"target-data".to_vec()).unwrap();
    api::merge_database(target_id.clone(), source_path.to_string_lossy().into_owned(), "pw".into(), None).unwrap();
    api::save_database(target_id.clone(), None).unwrap();
    api::close_database(target_id.clone()).unwrap();

    let info = api::open_database(api::OpenRequest {
        path: target_path.to_string_lossy().into_owned(),
        password: "pw".into(),
        keyfile_path: None,
    }).unwrap();
    let entries = api::list_entries(info.id.clone(), None, String::new()).unwrap();
    let from_source = entries.iter().find(|e| e.title == "FromSource").unwrap();
    assert_eq!(api::get_attachment(info.id.clone(), from_source.uuid.clone(), "source.txt".into()).unwrap(), b"source-data");
    let in_target = entries.iter().find(|e| e.title == "InTarget").unwrap();
    assert_eq!(api::get_attachment(info.id.clone(), in_target.uuid.clone(), "target.txt".into()).unwrap(), b"target-data");
    api::close_database(info.id).unwrap();
    let _ = std::fs::remove_file(&target_path);
    let _ = std::fs::remove_file(&source_path);
}

#[test]
fn yubikey_generated_challenge_is_usable_length() {
    let c = rust_lib_gardecrin::core::yubikey::new_challenge();
    assert!(!c.is_empty());
    assert!(c.len() <= rust_lib_gardecrin::core::yubikey::MAX_CHALLENGE);
}

#[test]
fn change_password_preserves_extra_hardware_key() {
    let path = temp_kdbx();
    let key_hex = "ab".repeat(32);
    let info = api::yubikey_create_database(
        api::CreateRequest {
            path: path.to_string_lossy().into_owned(),
            password: "pw".into(),
            keyfile_path: None,
            name: "Yubi".into(),
            kdf: "AES-KDF".into(),
            cipher: "AES-256-CBC".into(),
            memory_mb: 16,
            iterations: 6000,
        },
        key_hex.clone(),
    )
    .unwrap();
    api::change_password(info.id.clone(), "newpw".into(), None).unwrap();
    api::close_database(info.id).unwrap();

    let plain = api::open_database(api::OpenRequest {
        path: path.to_string_lossy().into_owned(),
        password: "newpw".into(),
        keyfile_path: None,
    });
    assert!(plain.is_err(), "without the extra key the vault must not open");

    let opened = api::yubikey_open_database(
        api::OpenRequest {
            path: path.to_string_lossy().into_owned(),
            password: "newpw".into(),
            keyfile_path: None,
        },
        key_hex,
    )
    .unwrap();
    assert_eq!(opened.name, "Yubi");
    api::close_database(opened.id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn save_as_switches_subsequent_saves_to_new_path() {
    let (id, old_path) = create();
    let new_path = temp_kdbx();
    let g = group_uuid(&id);
    api::create_entry(id.clone(), g.clone(), new_detail("BeforeCopy")).unwrap();
    api::save_database(id.clone(), Some(new_path.to_string_lossy().into_owned())).unwrap();
    api::create_entry(id.clone(), g, new_detail("AfterCopy")).unwrap();
    api::save_database(id.clone(), None).unwrap();
    api::close_database(id).unwrap();

    let opened = api::open_database(api::OpenRequest {
        path: new_path.to_string_lossy().into_owned(),
        password: "pw".into(),
        keyfile_path: None,
    }).unwrap();
    let titles: Vec<String> = api::list_entries(opened.id.clone(), None, String::new()).unwrap().into_iter().map(|e| e.title).collect();
    assert!(titles.contains(&"BeforeCopy".to_string()));
    assert!(titles.contains(&"AfterCopy".to_string()), "later saves must go to the save-as path");
    api::close_database(opened.id).unwrap();
    let _ = std::fs::remove_file(&old_path);
    let _ = std::fs::remove_file(&new_path);
}

#[test]
fn recycle_bin_lists_and_restores_entries_from_deleted_groups() {
    let (id, path) = create();
    let root = group_uuid(&id);
    let meta = api::get_meta(id.clone()).unwrap();
    assert!(meta.recycle_bin_enabled);
    assert!(!meta.recycle_bin_uuid.is_empty());
    let sub = api::create_group(id.clone(), root.clone(), "Sub".into()).unwrap();
    let uuid = api::create_entry(id.clone(), sub.clone(), new_detail("InDeletedGroup")).unwrap();
    api::delete_group(id.clone(), sub).unwrap();
    let bin = api::list_recycle_bin(id.clone()).unwrap();
    assert!(bin.iter().any(|r| r.uuid == uuid), "entries inside deleted groups must be listed");
    api::restore_from_recycle(id.clone(), uuid.clone(), root.clone()).unwrap();
    let restored = api::get_entry(id.clone(), uuid).unwrap();
    assert_eq!(restored.group_uuid, root);
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}


#[test]
fn merge_applies_permanent_deletions_from_source() {
    let (id, path) = create();
    let g = group_uuid(&id);
    let uuid = api::create_entry(id.clone(), g, new_detail("ToDelete")).unwrap();
    api::save_database(id.clone(), None).unwrap();

    // Copy the saved vault and permanently delete the entry in the copy.
    let source_path = temp_kdbx();
    std::fs::copy(&path, &source_path).unwrap();
    let source = api::open_database(api::OpenRequest {
        path: source_path.to_string_lossy().into_owned(),
        password: "pw".into(),
        keyfile_path: None,
    }).unwrap();
    let source_entries = api::list_entries(source.id.clone(), None, String::new()).unwrap();
    let source_uuid = source_entries.iter().find(|e| e.uuid == uuid).unwrap().uuid.clone();
    api::delete_entry(source.id.clone(), source_uuid, false).unwrap();
    api::save_database(source.id.clone(), None).unwrap();
    api::close_database(source.id).unwrap();

    api::merge_database(id.clone(), source_path.to_string_lossy().into_owned(), "pw".into(), None).unwrap();
    let remaining = api::list_entries(id.clone(), None, String::new()).unwrap();
    assert!(remaining.is_empty(), "entry deleted in source must be removed on merge");
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
    let _ = std::fs::remove_file(&source_path);
}

#[test]
fn csv_roundtrip_handles_quotes_commas_and_newlines() {
    let (source_id, source_path) = create();
    let root = group_uuid(&source_id);
    let work = api::create_group(source_id.clone(), root, "Work".into()).unwrap();
    let g = api::create_group(source_id.clone(), work, "Sub".into()).unwrap();
    let mut detail = new_detail("Hello, \"World\"");
    detail.fields.push(api::FieldDto { key: "URL".into(), value: "https://example.com/a,b".into(), protected: false });
    detail.fields.push(api::FieldDto { key: "Notes".into(), value: "line1\nline2, with comma".into(), protected: false });
    api::create_entry(source_id.clone(), g, detail).unwrap();
    let csv = api::export_csv(source_id.clone()).unwrap();
    let csv_path = std::env::temp_dir().join(format!("gardecrin-csv-{}-{}.csv", std::process::id(), std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos()));
    std::fs::write(&csv_path, csv).unwrap();

    let (target_id, target_path) = create();
    let imported = api::import_csv(target_id.clone(), csv_path.to_string_lossy().into_owned(), None).unwrap();
    assert_eq!(imported, 1);
    let rows = api::list_entries(target_id.clone(), None, String::new()).unwrap();
    assert_eq!(rows.len(), 1);
    let sub = api::list_groups(target_id.clone()).unwrap().into_iter().find(|g| g.name == "Sub" && g.depth == 2).expect("nested group should be recreated");
    assert_eq!(api::list_entries(target_id.clone(), Some(sub.uuid), String::new()).unwrap().len(), 1);
    let detail = api::get_entry(target_id.clone(), rows[0].uuid.clone()).unwrap();
    assert_eq!(value(&detail, "Title"), "Hello, \"World\"");
    assert_eq!(value(&detail, "URL"), "https://example.com/a,b");
    assert_eq!(value(&detail, "Notes"), "line1\nline2, with comma");
    api::close_database(target_id).unwrap();
    api::close_database(source_id).unwrap();
    let _ = std::fs::remove_file(&source_path);
    let _ = std::fs::remove_file(&target_path);
    let _ = std::fs::remove_file(&csv_path);
}

#[test]
fn dirty_flag_tracks_unsaved_changes() {
    let (id, path) = create();
    assert!(!api::database_dirty(id.clone()).unwrap());
    let g = group_uuid(&id);
    api::create_entry(id.clone(), g, new_detail("Dirty")).unwrap();
    assert!(api::database_dirty(id.clone()).unwrap());
    api::save_database(id.clone(), None).unwrap();
    assert!(!api::database_dirty(id.clone()).unwrap());
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn recycle_bin_entries_excluded_from_normal_queries() {
    let (id, path) = create();
    let root = group_uuid(&id);
    let uuid = api::create_entry(id.clone(), root.clone(), new_detail("DeletedSecret")).unwrap();
    api::delete_entry(id.clone(), uuid, true).unwrap();
    assert!(api::list_entries(id.clone(), None, String::new()).unwrap().is_empty());
    assert!(api::list_entries(id.clone(), Some(root), String::new()).unwrap().is_empty());
    let bin_uuid = api::get_meta(id.clone()).unwrap().recycle_bin_uuid;
    assert_eq!(api::list_entries(id.clone(), Some(bin_uuid.clone()), String::new()).unwrap().len(), 1);
    assert!(!api::export_csv(id.clone()).unwrap().contains("DeletedSecret"));
    assert!(api::delete_group(id.clone(), bin_uuid).is_err(), "recycle bin group must not be deletable");
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn recycle_bin_rejects_direct_entry_creation_moves_and_subgroups() {
    let (id, path) = create();
    let root = group_uuid(&id);
    let bin = api::get_meta(id.clone()).unwrap().recycle_bin_uuid;
    let uuid = api::create_entry(id.clone(), root.clone(), new_detail("Live")).unwrap();
    assert!(api::create_entry(id.clone(), bin.clone(), new_detail("Nope")).is_err());
    assert!(api::move_entry(id.clone(), uuid.clone(), bin.clone()).is_err());
    assert!(api::create_group(id.clone(), bin, "Nope".into()).is_err());
    assert_eq!(api::list_entries(id.clone(), None, String::new()).unwrap().len(), 1);
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn keeshare_and_merge_preserve_custom_icons() {
    let (source_id, source_path) = create();
    let root = group_uuid(&source_id);
    let uuid = api::create_entry(source_id.clone(), root.clone(), new_detail("IconEntry")).unwrap();
    let icon_uuid = api::add_custom_icon(source_id.clone(), vec![0x89, 0x50, 0x4e, 0x47, 1, 2, 3]).unwrap();
    api::set_entry_icon(source_id.clone(), uuid.clone(), Some(5), Some(icon_uuid.clone())).unwrap();

    let share = std::env::temp_dir().join(format!("gardecrin-share-icon-{}-{}.kdbx", std::process::id(), std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos()));
    api::export_group(source_id.clone(), root, share.to_string_lossy().into_owned(), "sharepw".into()).unwrap();

    let (target_id, target_path) = create();
    api::import_group(target_id.clone(), share.to_string_lossy().into_owned(), "sharepw".into(), None).unwrap();
    let icons = api::list_custom_icons(target_id.clone()).unwrap();
    assert!(icons.iter().any(|i| i.uuid == icon_uuid), "share import must copy custom icons");
    let imported = api::list_entries(target_id.clone(), None, String::new()).unwrap();
    let imported_entry = imported.iter().find(|e| e.title == "IconEntry").unwrap();
    assert_eq!(api::get_entry(target_id.clone(), imported_entry.uuid.clone()).unwrap().custom_icon_uuid, icon_uuid);
    api::close_database(target_id).unwrap();
    api::close_database(source_id).unwrap();
    let _ = std::fs::remove_file(&source_path);
    let _ = std::fs::remove_file(&target_path);
    let _ = std::fs::remove_file(&share);
}

#[test]
fn merge_moved_entry_does_not_duplicate_uuid() {
    let (id, path) = create();
    let root = group_uuid(&id);
    let g1 = api::create_group(id.clone(), root.clone(), "G1".into()).unwrap();
    let g2 = api::create_group(id.clone(), root, "G2".into()).unwrap();
    let uuid = api::create_entry(id.clone(), g1.clone(), new_detail("Moved")).unwrap();
    api::save_database(id.clone(), None).unwrap();

    let source_path = temp_kdbx();
    std::fs::copy(&path, &source_path).unwrap();
    let source = api::open_database(api::OpenRequest {
        path: source_path.to_string_lossy().into_owned(),
        password: "pw".into(),
        keyfile_path: None,
    }).unwrap();
    api::move_entry(source.id.clone(), uuid.clone(), g2.clone()).unwrap();
    api::save_database(source.id.clone(), None).unwrap();
    api::close_database(source.id).unwrap();

    api::merge_database(id.clone(), source_path.to_string_lossy().into_owned(), "pw".into(), None).unwrap();
    let all = api::list_entries(id.clone(), None, String::new()).unwrap();
    let matches: Vec<_> = all.iter().filter(|e| e.uuid == uuid).collect();
    assert_eq!(matches.len(), 1, "merged entry must appear exactly once");
    assert_eq!(matches[0].group_uuid, g2, "entry should follow the moved group");
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
    let _ = std::fs::remove_file(&source_path);
}

#[test]
fn disabling_recycle_bin_makes_deletes_permanent() {
    let (id, path) = create();
    let root = group_uuid(&id);
    let meta = api::get_meta(id.clone()).unwrap();
    api::set_meta(id.clone(), meta.name, meta.description, meta.default_user_name, false, meta.history_max_items).unwrap();
    let uuid = api::create_entry(id.clone(), root.clone(), new_detail("Gone")).unwrap();
    api::delete_entry(id.clone(), uuid.clone(), true).unwrap();
    assert!(api::get_entry(id.clone(), uuid).is_err(), "entry should not be recycled when recycle bin is disabled");
    assert!(api::list_recycle_bin(id.clone()).is_err());

    let sub = api::create_group(id.clone(), root, "DeletedGroup".into()).unwrap();
    api::create_entry(id.clone(), sub.clone(), new_detail("InsideGone")).unwrap();
    api::delete_group(id.clone(), sub).unwrap();
    assert!(api::list_entries(id.clone(), None, String::new()).unwrap().is_empty());
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn disabling_recycle_bin_keeps_existing_bin_entries_hidden_from_root() {
    let (id, path) = create();
    let root = group_uuid(&id);
    let uuid = api::create_entry(id.clone(), root, new_detail("OldTrash")).unwrap();
    api::delete_entry(id.clone(), uuid, true).unwrap();
    let meta = api::get_meta(id.clone()).unwrap();
    api::set_meta(id.clone(), meta.name, meta.description, meta.default_user_name, false, meta.history_max_items).unwrap();
    assert!(api::list_entries(id.clone(), None, String::new()).unwrap().is_empty());
    assert_eq!(api::list_entries(id.clone(), Some(meta.recycle_bin_uuid), String::new()).unwrap().len(), 1);
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn recycle_bin_subtree_rejects_targets() {
    let (id, path) = create();
    let root = group_uuid(&id);
    let bin = api::get_meta(id.clone()).unwrap().recycle_bin_uuid;
    let sub = api::create_group(id.clone(), root.clone(), "TrashGroup".into()).unwrap();
    api::create_entry(id.clone(), sub.clone(), new_detail("Nested")).unwrap();
    api::delete_group(id.clone(), sub.clone()).unwrap();
    // Find the deleted group now living under the recycle bin.
    let groups = api::list_groups(id.clone()).unwrap();
    let trash_group = groups.iter().find(|g| g.name == "TrashGroup").unwrap().clone();
    let live = api::create_entry(id.clone(), root.clone(), new_detail("Live")).unwrap();
    assert!(api::create_entry(id.clone(), trash_group.uuid.clone(), new_detail("Bad")).is_err());
    assert!(api::move_entry(id.clone(), live.clone(), trash_group.uuid.clone()).is_err());
    assert!(api::create_group(id.clone(), trash_group.uuid.clone(), "Child".into()).is_err());
    let trash_entry = api::list_recycle_bin(id.clone()).unwrap();
    assert_eq!(trash_entry.len(), 1);
    assert!(api::restore_from_recycle(id.clone(), trash_entry[0].uuid.clone(), trash_group.uuid).is_err());
    api::close_database(id).unwrap();
    let _ = std::fs::remove_file(&path);
}
