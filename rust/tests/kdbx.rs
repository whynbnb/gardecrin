use std::io::Cursor;

use keepass::{Database as RefDatabase, DatabaseKey};
use rust_lib_gardecrin::core::crypto::OuterCipher;
use rust_lib_gardecrin::core::format;
use rust_lib_gardecrin::core::model::{Entry, Kdf, Value};
use rust_lib_gardecrin::core::totp;

fn database(kdf: Kdf, cipher: OuterCipher, kdbx4: bool) -> rust_lib_gardecrin::core::model::Database {
    let mut db = rust_lib_gardecrin::core::model::Database::new("测试库", kdf, cipher);
    if !kdbx4 {
        db.version_major = 3;
        db.version_minor = 1;
        db.compression = 1;
        db.transform_rounds = 6000;
        db.transform_seed = vec![7u8; 32];
        db.protected_stream_key = vec![9u8; 32];
        db.stream_start_bytes = vec![3u8; 32];
        db.inner_random_stream = rust_lib_gardecrin::core::crypto::InnerCipherKind::Salsa20;
    }
    let mut entry = Entry::new();
    entry.set("Title", "GitHub".into(), None);
    entry.set("UserName", "alice".into(), None);
    entry.set("Password", "s3cr3t-密码".into(), Some(true));
    entry.set("URL", "https://example.com".into(), None);
    entry.set("otp", "otpauth://totp/GitHub:alice?secret=JBSWY3DPEHPK3PXP&issuer=GitHub".into(), None);
    db.root.entries.push(entry);
    db
}

fn roundtrip(kdf: Kdf, cipher: OuterCipher, kdbx4: bool) {
    let source = database(kdf, cipher, kdbx4);
    let bytes = format::save(&source, "master-password", None).unwrap();
    let opened = format::open(&bytes, "master-password", None).unwrap();
    assert_eq!(opened.meta.database_name, "测试库");
    assert_eq!(opened.root.entries.len(), 1);
    let entry = &opened.root.entries[0];
    assert_eq!(entry.title(), "GitHub");
    assert_eq!(entry.username(), "alice");
    assert_eq!(entry.get("Password"), "s3cr3t-密码");
    assert!(entry.fields.iter().any(|(k, v)| k == "Password" && v.protected));
    assert!(format::verify_key(&bytes, "master-password", None));
    assert!(!format::verify_key(&bytes, "wrong-password", None));
}

#[test]
fn kdbx4_argon2id_aes_roundtrip() {
    roundtrip(
        Kdf::Argon2id {
            salt: vec![1u8; 32],
            memory: 32 * 1024 * 1024,
            iterations: 2,
            parallelism: 2,
            version: 0x13,
        },
        OuterCipher::Aes256Cbc,
        true,
    );
}

#[test]
fn kdbx4_argon2d_chacha20_roundtrip() {
    roundtrip(
        Kdf::Argon2d {
            salt: vec![2u8; 32],
            memory: 16 * 1024 * 1024,
            iterations: 2,
            parallelism: 1,
            version: 0x13,
        },
        OuterCipher::ChaCha20,
        true,
    );
}

#[test]
fn kdbx4_aeskdf_twofish_roundtrip() {
    roundtrip(
        Kdf::Aes { seed: vec![4u8; 32], rounds: 6000 },
        OuterCipher::TwofishCbc,
        true,
    );
}

#[test]
fn kdbx3_aeskdf_roundtrip() {
    roundtrip(Kdf::Aes { seed: vec![5u8; 32], rounds: 6000 }, OuterCipher::Aes256Cbc, false);
}

#[test]
fn keepass_crate_can_open_our_kdbx4() {
    let source = database(
        Kdf::Argon2id {
            salt: vec![6u8; 32],
            memory: 16 * 1024 * 1024,
            iterations: 2,
            parallelism: 1,
            version: 0x13,
        },
        OuterCipher::Aes256Cbc,
        true,
    );
    let bytes = format::save(&source, "master-password", None).unwrap();
    let mut cursor = Cursor::new(bytes);
    let key = DatabaseKey::new().with_password("master-password");
    let parsed = RefDatabase::open(&mut cursor, key).expect("keepass-rs should read our file");
    assert_eq!(parsed.root.name, "Root");
    let title = parsed
        .root
        .entries
        .first()
        .and_then(|e| e.get_title())
        .unwrap_or_default();
    assert_eq!(title, "GitHub");
}

#[test]
fn totp_rfc_vector() {
    let config = totp::OtpConfig::from_uri(
        "otpauth://totp/Example:alice?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&digits=8&period=30&algorithm=SHA1",
    )
    .unwrap();
    assert_eq!(totp::totp(&config, 59), "94287082");
    assert_eq!(totp::totp(&config, 1111111109), "07081804");
}

#[test]
fn keyfile_v2_generation_and_parse() {
    let xml = rust_lib_gardecrin::core::keyfile::generate_keyfile_xml();
    let key = rust_lib_gardecrin::core::keyfile::parse_keyfile(xml.as_bytes()).unwrap();
    assert_eq!(key.len(), 32);
}

#[test]
fn kdbx3_attachment_roundtrip_and_interop() {
    use rust_lib_gardecrin::core::model::Attachment;
    let mut db = database(
        Kdf::Aes { seed: vec![5u8; 32], rounds: 6000 },
        OuterCipher::Aes256Cbc,
        false,
    );
    db.root.entries[0].attachments.push(Attachment {
        name: "note.txt".into(),
        reference: usize::MAX,
        data: b"hello-kdbx3".to_vec(),
    });
    let bytes = format::save(&db, "master-password", None).unwrap();
    let opened = format::open(&bytes, "master-password", None).unwrap();
    let att = &opened.root.entries[0].attachments[0];
    assert_eq!(att.name, "note.txt");
    assert_eq!(att.data, b"hello-kdbx3");

    let mut cursor = Cursor::new(bytes);
    let key = DatabaseKey::new().with_password("master-password");
    let parsed = RefDatabase::open(&mut cursor, key);
    assert!(parsed.is_ok(), "keepass-rs should read our KDBX3: {:?}", parsed.err());
}

#[test]
fn kdbx4_salsa20_inner_stream_roundtrip_and_interop() {
    use rust_lib_gardecrin::core::crypto::InnerCipherKind;
    let mut db = database(
        Kdf::Argon2id { salt: vec![8u8; 32], memory: 16 * 1024 * 1024, iterations: 2, parallelism: 1, version: 0x13 },
        OuterCipher::Aes256Cbc,
        true,
    );
    db.inner_random_stream = InnerCipherKind::Salsa20;
    let bytes = format::save(&db, "master-password", None).unwrap();
    let opened = format::open(&bytes, "master-password", None).unwrap();
    assert_eq!(opened.root.entries[0].get("Password"), "s3cr3t-密码");
    let mut cursor = Cursor::new(bytes);
    let key = DatabaseKey::new().with_password("master-password");
    let parsed = RefDatabase::open(&mut cursor, key);
    assert!(parsed.is_ok(), "keepass-rs should read KDBX4 Salsa20: {:?}", parsed.err());
}

#[test]
fn totp_algorithm_names_and_timeotp_defaults() {
    let fields = |pairs: &[(&str, &str)]| -> Vec<(String, String)> {
        pairs.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect()
    };
    // KeePassXC's TimeOtp-* fields use names like HMAC-SHA-256 and may omit
    // length/period, which default to 6/30.
    let config = totp::config_for_fields(&fields(&[
        ("TimeOtp-Secret-Base32", "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"),
        ("TimeOtp-Algorithm", "HMAC-SHA-256"),
    ]))
    .unwrap();
    assert_eq!(config.digits, 6);
    assert_eq!(config.period, 30);
    // HMAC-SHA-256 with this 20-byte secret at counter 1, truncated to 6 digits.
    assert_eq!(totp::totp(&config, 59), "247374");

    let legacy = totp::config_for_fields(&fields(&[
        ("TOTP Seed", "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"),
    ]))
    .unwrap();
    assert_eq!(legacy.digits, 6);
    assert_eq!(legacy.period, 30);

    assert!(totp::decode_base32("not-base32-1!").is_none());
    assert!(totp::decode_base32("").is_none());
}

#[test]
fn invalid_xml_control_characters_are_dropped() {
    let mut db = database(
        Kdf::Aes { seed: vec![5u8; 32], rounds: 6000 },
        OuterCipher::Aes256Cbc,
        true,
    );
    db.root.entries[0].set("Title", "bad\u{0001}title".into(), None);
    let bytes = format::save(&db, "master-password", None).unwrap();
    let opened = format::open(&bytes, "master-password", None).unwrap();
    assert_eq!(opened.root.entries[0].title(), "badtitle");
    assert!(format::verify_key(&bytes, "master-password", None));
}
