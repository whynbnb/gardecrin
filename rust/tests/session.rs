use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

use rust_lib_gardecrin::api;
use rust_lib_gardecrin::core::crypto::OuterCipher;
use rust_lib_gardecrin::core::format;
use rust_lib_gardecrin::core::model::{Database, Entry, Kdf};

fn temp_kdbx() -> PathBuf {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    std::env::temp_dir().join(format!(
        "gardecrin-session-{}-{}.kdbx",
        std::process::id(),
        nanos
    ))
}

#[test]
fn opened_database_session_id_is_usable() {
    let mut db = Database::new(
        "会话测试",
        Kdf::Aes {
            seed: vec![1u8; 32],
            rounds: 6000,
        },
        OuterCipher::Aes256Cbc,
    );
    let mut entry = Entry::new();
    entry.set("Title", "示例".into(), None);
    db.root.entries.push(entry);
    let bytes = format::save(&db, "pw", None).unwrap();
    let path = temp_kdbx();
    std::fs::write(&path, &bytes).unwrap();

    let info = api::open_database(api::OpenRequest {
        path: path.to_string_lossy().into_owned(),
        password: "pw".into(),
        keyfile_path: None,
    })
    .expect("open should succeed");

    assert!(
        !info.id.is_empty(),
        "opened session must have a non-empty id"
    );
    assert!(api::list_databases().iter().any(|v| v.id == info.id));
    assert!(api::list_groups(info.id.clone()).unwrap().len() >= 1);
    assert_eq!(api::get_meta(info.id.clone()).unwrap().name, "会话测试");
    let rows = api::list_entries(info.id.clone(), None, String::new()).unwrap();
    assert_eq!(rows.len(), 1);
    api::get_entry(info.id.clone(), rows[0].uuid.clone()).unwrap();
    api::close_database(info.id).unwrap();
    let _ = std::fs::remove_file(&path);
}

#[test]
fn empty_password_roundtrip() {
    let dir = std::env::temp_dir();
    let nanos = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
    let path = dir.join(format!("gardecrin-empty-{}-{}.kdbx", std::process::id(), nanos));
    let info = api::create_database(api::CreateRequest {
        path: path.to_string_lossy().into_owned(),
        password: String::new(),
        keyfile_path: None,
        name: "空密码库".into(),
        kdf: "AES-KDF".into(),
        cipher: "AES-256-CBC".into(),
        memory_mb: 16,
        iterations: 6000,
    })
    .expect("create with empty password should succeed");
    assert_eq!(api::get_meta(info.id.clone()).unwrap().name, "空密码库");
    assert!(api::list_entries(info.id.clone(), None, String::new()).is_ok());
    api::close_database(info.id).unwrap();

    // Re-open from disk with an empty password.
    let bytes = std::fs::read(&path).unwrap();
    format::open(&bytes, "", None).expect("open with empty password should succeed");
    let _ = std::fs::remove_file(&path);
}

#[test]
fn created_database_session_id_is_usable() {
    let path = temp_kdbx();
    let info = api::create_database(api::CreateRequest {
        path: path.to_string_lossy().into_owned(),
        password: "pw".into(),
        keyfile_path: None,
        name: "新建库".into(),
        kdf: "AES-KDF".into(),
        cipher: "AES-256-CBC".into(),
        memory_mb: 16,
        iterations: 6000,
    })
    .expect("create should succeed");

    assert!(
        !info.id.is_empty(),
        "created session must have a non-empty id"
    );
    assert!(api::list_groups(info.id.clone()).unwrap().len() >= 1);
    assert_eq!(api::get_meta(info.id.clone()).unwrap().name, "新建库");
    api::close_database(info.id).unwrap();
    let _ = std::fs::remove_file(&path);
}
