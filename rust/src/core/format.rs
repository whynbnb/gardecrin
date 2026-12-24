use std::io::{Read, Write};

use flate2::read::GzDecoder;
use flate2::write::GzEncoder;
use flate2::Compression;

use crate::core::crypto::*;
use crate::core::model::*;
use crate::core::variant::{self, VariantDict, VariantValue};
use crate::core::xml;

const SIG1: u32 = 0x9AA2D903;
const SIG2: u32 = 0xB54BFB67;

#[derive(Clone, Debug)]
struct Header {
    version: u32,
    fields: Vec<(u8, Vec<u8>)>,
    raw: Vec<u8>,
    body_start: usize,
    kdbx4: bool,
}

impl Header {
    fn get(&self, id: u8) -> Option<&[u8]> {
        self.fields.iter().find(|(k, _)| *k == id).map(|(_, v)| v.as_slice())
    }

    fn u32(&self, id: u8) -> Option<u32> {
        self.get(id).and_then(|v| v.try_into().ok()).map(u32::from_le_bytes)
    }

    fn u64(&self, id: u8) -> Option<u64> {
        self.get(id).and_then(|v| v.try_into().ok()).map(u64::from_le_bytes)
    }
}

fn parse_header(data: &[u8]) -> Result<Header, String> {
    if data.len() < 12 {
        return Err("file too short".into());
    }
    let sig1 = u32::from_le_bytes(data[0..4].try_into().unwrap());
    let sig2 = u32::from_le_bytes(data[4..8].try_into().unwrap());
    let version = u32::from_le_bytes(data[8..12].try_into().unwrap());
    if sig1 != SIG1 || sig2 != SIG2 {
        return Err("not a KeePass database".into());
    }
    let major = version >> 16;
    let minor = version & 0xffff;
    if major != 3 && major != 4 {
        return Err(format!("unsupported KDBX version {major}.{minor}"));
    }
    let kdbx4 = major >= 4;
    let mut pos = 12usize;
    let mut fields = Vec::new();
    loop {
        if pos >= data.len() {
            return Err("unexpected end of header".into());
        }
        let id = data[pos];
        pos += 1;
        let len = if kdbx4 {
            let v = data.get(pos..pos + 4).ok_or("unexpected end of header")?;
            pos += 4;
            u32::from_le_bytes(v.try_into().unwrap()) as usize
        } else {
            let v = data.get(pos..pos + 2).ok_or("unexpected end of header")?;
            pos += 2;
            u16::from_le_bytes(v.try_into().unwrap()) as usize
        };
        let value = data.get(pos..pos + len).ok_or("unexpected end of header field")?.to_vec();
        pos += len;
        let is_end = id == 0;
        fields.push((id, value));
        if is_end {
            break;
        }
    }
    Ok(Header {
        version,
        fields,
        raw: data[..pos].to_vec(),
        body_start: pos,
        kdbx4,
    })
}

fn composite_candidates(password: &str, keyfile: Option<Vec<u8>>, extra: Option<&[u8]>) -> Vec<[u8; 32]> {
    let pw_hash = sha256(&[password.as_bytes()]);
    let mut primary = Vec::new();
    primary.extend_from_slice(&pw_hash);
    if let Some(kf) = &keyfile {
        primary.extend_from_slice(kf);
    }
    if let Some(e) = extra {
        primary.extend_from_slice(e);
    }
    let mut out = vec![sha256(&[&primary])];
    if password.is_empty() {
        if let Some(kf) = keyfile {
            out.push(sha256(&[&kf]));
        }
        if let Some(e) = extra {
            out.push(sha256(&[e]));
        }
    }
    out
}

fn kdf_from_dict(dict: &VariantDict, kdbx3_seed: Option<&[u8]>, kdbx3_rounds: Option<u64>) -> Result<Kdf, String> {
    if let (Some(seed), Some(rounds)) = (kdbx3_seed, kdbx3_rounds) {
        return Ok(Kdf::Aes { seed: seed.to_vec(), rounds });
    }
    let uuid = variant::bytes(dict, "$UUID").ok_or("KDF UUID missing")?;
    let id = hex::encode(&uuid);
    let salt = variant::bytes(dict, "S").ok_or("KDF salt missing")?;
    match id.as_str() {
        crate::core::crypto::KDF_AES | crate::core::crypto::KDF_AES_KDBX3 => Ok(Kdf::Aes {
            seed: salt,
            rounds: variant::u64v(dict, "R").unwrap_or(6000),
        }),
        crate::core::crypto::KDF_ARGON2D | crate::core::crypto::KDF_ARGON2ID => {
            let mk = |salt: Vec<u8>| {
                if id == crate::core::crypto::KDF_ARGON2D {
                    Kdf::Argon2d {
                        salt,
                        memory: variant::u64v(dict, "M").unwrap_or(64 * 1024 * 1024),
                        iterations: variant::u64v(dict, "I").unwrap_or(2),
                        parallelism: variant::u64v(dict, "P").unwrap_or(2) as u32,
                        version: variant::u64v(dict, "V").unwrap_or(0x13) as u32,
                    }
                } else {
                    Kdf::Argon2id {
                        salt,
                        memory: variant::u64v(dict, "M").unwrap_or(64 * 1024 * 1024),
                        iterations: variant::u64v(dict, "I").unwrap_or(2),
                        parallelism: variant::u64v(dict, "P").unwrap_or(2) as u32,
                        version: variant::u64v(dict, "V").unwrap_or(0x13) as u32,
                    }
                }
            };
            Ok(mk(salt))
        }
        _ => Err(format!("unsupported KDF {id}")),
    }
}

fn transform(kdf: &Kdf, composite: &[u8]) -> Result<[u8; 32], String> {
    match kdf {
        Kdf::Aes { seed, rounds } => aes_kdf(composite, seed, *rounds).map_err(|e| e.to_string()),
        Kdf::Argon2d { salt, memory, iterations, parallelism, version }
        | Kdf::Argon2id { salt, memory, iterations, parallelism, version } => {
            let algorithm = if matches!(kdf, Kdf::Argon2d { .. }) {
                argon2::Algorithm::Argon2d
            } else {
                argon2::Algorithm::Argon2id
            };
            let ver = if *version == 0x10 { argon2::Version::V0x10 } else { argon2::Version::V0x13 };
            argon2_kdf(composite, salt, algorithm, ver, *memory, *iterations, *parallelism).map_err(|e| e.to_string())
        }
    }
}

fn decompress(data: &[u8], compression: u8) -> Result<Vec<u8>, String> {
    if compression == 0 {
        return Ok(data.to_vec());
    }
    let mut out = Vec::new();
    GzDecoder::new(data).read_to_end(&mut out).map_err(|e| format!("gzip: {e}"))?;
    Ok(out)
}

fn compress(data: &[u8], compression: u8) -> Result<Vec<u8>, String> {
    if compression == 0 {
        return Ok(data.to_vec());
    }
    let mut encoder = GzEncoder::new(Vec::new(), Compression::default());
    encoder.write_all(data).map_err(|e| e.to_string())?;
    encoder.finish().map_err(|e| e.to_string())
}

fn read_hmac_blocks(data: &[u8], hmac_key: &[u8]) -> Result<Vec<u8>, String> {
    let mut pos = 0usize;
    let mut index = 0u64;
    let mut out = Vec::new();
    while pos < data.len() {
        if pos + 36 > data.len() {
            return Err("truncated HMAC block".into());
        }
        let hmac = &data[pos..pos + 32];
        let size_bytes = &data[pos + 32..pos + 36];
        let size = u32::from_le_bytes(size_bytes.try_into().unwrap()) as usize;
        let block = data.get(pos + 36..pos + 36 + size).ok_or("truncated HMAC block data")?;
        let block_key = sha512(&[&index.to_le_bytes(), hmac_key]);
        let expected = hmac_sha256(&block_key, &[&index.to_le_bytes(), size_bytes, block]);
        if hmac != expected {
            return Err("HMAC block check failed".into());
        }
        pos += 36 + size;
        index += 1;
        if size == 0 {
            break;
        }
        out.extend_from_slice(block);
    }
    Ok(out)
}

fn write_hmac_blocks(data: &[u8], hmac_key: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    let mut index = 0u64;
    for chunk in data.chunks(1024 * 1024) {
        let size = (chunk.len() as u32).to_le_bytes();
        let block_key = sha512(&[&index.to_le_bytes(), hmac_key]);
        let hmac = hmac_sha256(&block_key, &[&index.to_le_bytes(), &size, chunk]);
        out.extend_from_slice(&hmac);
        out.extend_from_slice(&size);
        out.extend_from_slice(chunk);
        index += 1;
    }
    let size = 0u32.to_le_bytes();
    let block_key = sha512(&[&index.to_le_bytes(), hmac_key]);
    let hmac = hmac_sha256(&block_key, &[&index.to_le_bytes(), &size, &[]]);
    out.extend_from_slice(&hmac);
    out.extend_from_slice(&size);
    out
}

fn read_hashed_blocks(data: &[u8]) -> Result<Vec<u8>, String> {
    let mut pos = 0usize;
    let mut index = 0u32;
    let mut out = Vec::new();
    while pos + 40 <= data.len() {
        let _block_index = u32::from_le_bytes(data[pos..pos + 4].try_into().unwrap());
        let hash = &data[pos + 4..pos + 36];
        let size = u32::from_le_bytes(data[pos + 36..pos + 40].try_into().unwrap()) as usize;
        pos += 40;
        if size == 0 {
            break;
        }
        let block = data.get(pos..pos + size).ok_or("truncated hashed block")?;
        pos += size;
        if sha256(&[block]) != hash {
            return Err(format!("block hash mismatch at block {index}"));
        }
        out.extend_from_slice(block);
        index += 1;
    }
    Ok(out)
}

fn write_hashed_blocks(data: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    let mut index = 0u32;
    for chunk in data.chunks(1024 * 1024) {
        out.extend_from_slice(&index.to_le_bytes());
        out.extend_from_slice(&sha256(&[chunk]));
        out.extend_from_slice(&(chunk.len() as u32).to_le_bytes());
        out.extend_from_slice(chunk);
        index += 1;
    }
    out.extend_from_slice(&index.to_le_bytes());
    out.extend_from_slice(&[0u8; 32]);
    out.extend_from_slice(&0u32.to_le_bytes());
    out
}

struct InnerHeader {
    stream: InnerCipherKind,
    key: Vec<u8>,
    attachments: Vec<HeaderAttachment>,
    body_start: usize,
}

fn parse_inner_header(payload: &[u8]) -> Result<InnerHeader, String> {
    let mut pos = 0usize;
    let mut stream = InnerCipherKind::ChaCha20;
    let mut key = Vec::new();
    let mut attachments = Vec::new();
    loop {
        if pos >= payload.len() {
            return Err("unterminated inner header".into());
        }
        let id = payload[pos];
        pos += 1;
        let len = u32::from_le_bytes(payload.get(pos..pos + 4).ok_or("truncated inner header")?.try_into().unwrap()) as usize;
        pos += 4;
        let data = payload.get(pos..pos + len).ok_or("truncated inner header field")?;
        pos += len;
        match id {
            0 => break,
            1 => {
                let v = data.get(0..4).ok_or("invalid inner stream id")?;
                stream = InnerCipherKind::from_u32(u32::from_le_bytes(v.try_into().unwrap()))?;
            }
            2 => key = data.to_vec(),
            3 => {
                if let Some((flags, body)) = data.split_first() {
                    attachments.push(HeaderAttachment { flags: *flags, data: body.to_vec() });
                }
            }
            _ => {}
        }
    }
    Ok(InnerHeader { stream, key, attachments, body_start: pos })
}

fn dump_inner_header(db: &Database, stream_key: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    let id = db.inner_random_stream.as_u32().to_le_bytes();
    out.push(1);
    out.extend_from_slice(&(id.len() as u32).to_le_bytes());
    out.extend_from_slice(&id);
    out.push(2);
    out.extend_from_slice(&(stream_key.len() as u32).to_le_bytes());
    out.extend_from_slice(stream_key);
    for (index, data) in db.attachments.iter().enumerate() {
        let flags = db.header_attachments.get(index).map(|a| a.flags).unwrap_or(0);
        let mut body = Vec::with_capacity(data.len() + 1);
        body.push(flags);
        body.extend_from_slice(data);
        out.push(3);
        out.extend_from_slice(&(body.len() as u32).to_le_bytes());
        out.extend_from_slice(&body);
    }
    out.push(0);
    out.extend_from_slice(&0u32.to_le_bytes());
    out
}

fn resolve_attachments(db: &mut Database) {
    let attachments = db.attachments.clone();
    let meta_binaries = db.meta.meta_binaries.clone();
    let kdbx4 = db.is_kdbx4();
    fn resolve(reference: usize, pool: &[Vec<u8>], meta: &[(String, Vec<u8>)]) -> Option<Vec<u8>> {
        if let Some(data) = pool.get(reference) {
            return Some(data.clone());
        }
        // KDBX3 binaries live in Meta/Binaries keyed by their ID attribute.
        meta.iter()
            .find(|(id, _)| id == &reference.to_string())
            .or_else(|| meta.get(reference))
            .map(|(_, data)| data.clone())
    }
    fn update(group: &mut Group, pool: &[Vec<u8>], meta: &[(String, Vec<u8>)], kdbx4: bool) {
        for entry in &mut group.entries {
            for att in &mut entry.attachments {
                if att.reference != usize::MAX {
                    if let Some(data) = resolve(att.reference, pool, meta) {
                        att.data = data;
                    }
                }
                // KDBX3 is always written inline; KDBX4 keeps pool references.
                if !kdbx4 {
                    att.reference = usize::MAX;
                }
            }
            for history in &mut entry.history {
                for att in &mut history.attachments {
                    if att.reference != usize::MAX {
                        if let Some(data) = resolve(att.reference, pool, meta) {
                            att.data = data;
                        }
                    }
                    if !kdbx4 {
                        att.reference = usize::MAX;
                    }
                }
            }
        }
        for child in &mut group.groups {
            update(child, pool, meta, kdbx4);
        }
    }
    update(&mut db.root, &attachments, &meta_binaries, kdbx4);
}

fn open_with_composite(data: &[u8], header: &Header, composite: &[u8]) -> Result<Database, String> {
    let major = header.version >> 16;
    let minor = header.version & 0xffff;
    let cipher = OuterCipher::from_uuid(header.get(2).ok_or("missing cipher")?)?;
    let compression = header.u32(3).unwrap_or(1) as u8;
    let master_seed = header.get(4).ok_or("missing master seed")?.to_vec();
    let iv = header.get(7).ok_or("missing encryption IV")?.to_vec();

    let (kdf, transformed_key, hmac_key) = if header.kdbx4 {
        let dict = variant::parse(header.get(11).ok_or("missing KDF parameters")?)?;
        let kdf = kdf_from_dict(&dict, None, None)?;
        let transformed = transform(&kdf, composite)?;
        let hmac_key = sha512(&[&master_seed, &transformed, &[1u8]]);
        (kdf, transformed, Some(hmac_key))
    } else {
        let seed = header.get(5).ok_or("missing transform seed")?.to_vec();
        let rounds = header.u64(6).ok_or("missing transform rounds")?;
        let kdf = Kdf::Aes { seed, rounds };
        let transformed = transform(&kdf, composite)?;
        (kdf, transformed, None)
    };

    let master_key = sha256(&[&master_seed, &transformed_key]);
    let encrypted = if header.kdbx4 { &data[header.body_start + 64..] } else { &data[header.body_start..] };

    let (payload_compressed, inner) = if header.kdbx4 {
        let hmac_key = hmac_key.unwrap();
        let header_hmac = data
            .get(header.body_start + 32..header.body_start + 64)
            .ok_or("missing header HMAC")?;
        let header_hmac_key = sha512(&[&u64::MAX.to_le_bytes(), &hmac_key]);
        let expected = hmac_sha256(&header_hmac_key, &[&header.raw]);
        if header_hmac != expected {
            return Err("header hmac mismatch".into());
        }
        let payload_encrypted = read_hmac_blocks(encrypted, &hmac_key)?;
        let payload_compressed = cipher.decrypt(&master_key, &iv, &payload_encrypted)?;
        let payload = decompress(&payload_compressed, compression)?;
        let inner = parse_inner_header(&payload)?;
        (payload_compressed, inner)
    } else {
        let payload = cipher.decrypt(&master_key, &iv, encrypted)?;
        let start = header.get(9).ok_or("missing stream start bytes")?;
        if payload.len() < start.len() || &payload[..start.len()] != start {
            return Err("incorrect password or key file".into());
        }
        let blocks = read_hashed_blocks(&payload[start.len()..])?;
        let payload_compressed = blocks;
        let stream_id = InnerCipherKind::from_u32(header.u32(10).unwrap_or(2))?;
        let protected_key = header.get(8).unwrap_or(&[]).to_vec();
        let inner = InnerHeader {
            stream: stream_id,
            key: protected_key,
            attachments: Vec::new(),
            body_start: 0,
        };
        (payload_compressed, inner)
    };

    // The HMAC/hashed-block stream contains the compressed bytes; decompress to reach XML.
    let payload = decompress(&payload_compressed, compression)?;
    let xml_start = if header.kdbx4 { inner.body_start } else { 0 };
    let xml = String::from_utf8_lossy(&payload[xml_start..]).into_owned();
    let mut protected_stream = if header.kdbx4 {
        ProtectedStream::new(inner.stream, &inner.key)
    } else {
        ProtectedStream::kdbx3_key(inner.stream, &inner.key)
    };
    let (meta, root, deleted_objects, _meta_binaries) = xml::parse_database(&xml, &mut protected_stream)?;

    let mut db = Database {
        version_major: major as u16,
        version_minor: minor as u16,
        cipher,
        compression,
        kdf,
        master_seed,
        transform_seed: Vec::new(),
        transform_rounds: 0,
        encryption_iv: iv,
        protected_stream_key: Vec::new(),
        stream_start_bytes: Vec::new(),
        inner_random_stream: inner.stream,
        inner_stream_key: Vec::new(),
        header_attachments: inner.attachments.clone(),
        attachments: inner.attachments.iter().map(|a| a.data.clone()).collect(),
        meta,
        root,
        deleted_objects,
        // Preserve KDBX4 public custom data (header field 12) untouched.
        public_custom_data: header
            .get(12)
            .and_then(|raw| variant::parse(raw).ok())
            .unwrap_or_else(VariantDict::new),
    };
    if !header.kdbx4 {
        db.transform_seed = match &db.kdf { Kdf::Aes { seed, .. } => seed.clone(), _ => Vec::new() };
        db.transform_rounds = match &db.kdf { Kdf::Aes { rounds, .. } => *rounds, _ => 0 };
        db.protected_stream_key = inner.key;
        db.stream_start_bytes = header.get(9).unwrap_or(&[]).to_vec();
        db.inner_random_stream = inner.stream;
    }
    resolve_attachments(&mut db);
    Ok(db)
}

pub fn open(data: &[u8], password: &str, keyfile: Option<Vec<u8>>) -> Result<Database, String> {
    open_with_extra(data, password, keyfile, None)
}

/// Open using an additional raw key component (e.g. a YubiKey response).
pub fn open_with_extra(data: &[u8], password: &str, keyfile: Option<Vec<u8>>, extra: Option<&[u8]>) -> Result<Database, String> {
    let header = parse_header(data)?;
    let mut last_error = String::from("incorrect password or key file");
    for composite in composite_candidates(password, keyfile.clone(), extra) {
        match open_with_composite(data, &header, &composite) {
            Ok(db) => return Ok(db),
            Err(e) => last_error = e,
        }
    }
    Err(last_error)
}

fn dump_header_4(_db: &Database, master_seed: &[u8], iv: &[u8], kdf_dict: &VariantDict) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&SIG1.to_le_bytes());
    out.extend_from_slice(&SIG2.to_le_bytes());
    out.extend_from_slice(&0x00040001u32.to_le_bytes());
    let field = |id: u8, value: &[u8], out: &mut Vec<u8>| {
        out.push(id);
        out.extend_from_slice(&(value.len() as u32).to_le_bytes());
        out.extend_from_slice(value);
    };
    field(2, &_db.cipher.uuid(), &mut out);
    field(3, &(_db.compression as u32).to_le_bytes(), &mut out);
    field(4, master_seed, &mut out);
    field(7, iv, &mut out);
    field(11, &variant::dump(kdf_dict), &mut out);
    if !_db.public_custom_data.is_empty() {
        field(12, &variant::dump(&_db.public_custom_data), &mut out);
    }
    field(0, &[], &mut out);
    out
}

fn dump_header_3(db: &Database, master_seed: &[u8], iv: &[u8], transform_seed: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&SIG1.to_le_bytes());
    out.extend_from_slice(&SIG2.to_le_bytes());
    out.extend_from_slice(&0x00030001u32.to_le_bytes());
    let field = |id: u8, value: &[u8], out: &mut Vec<u8>| {
        out.push(id);
        out.extend_from_slice(&(value.len() as u16).to_le_bytes());
        out.extend_from_slice(value);
    };
    field(2, &db.cipher.uuid(), &mut out);
    field(3, &(db.compression as u32).to_le_bytes(), &mut out);
    field(4, master_seed, &mut out);
    field(5, transform_seed, &mut out);
    field(6, &db.transform_rounds.to_le_bytes(), &mut out);
    field(7, iv, &mut out);
    field(8, &db.protected_stream_key, &mut out);
    field(9, &db.stream_start_bytes, &mut out);
    field(10, &(db.inner_random_stream.as_u32()).to_le_bytes(), &mut out);
    field(0, &[], &mut out);
    out
}

pub fn save(db: &Database, password: &str, keyfile: Option<Vec<u8>>) -> Result<Vec<u8>, String> {
    save_with_extra(db, password, keyfile, None)
}

pub fn save_with_extra(db: &Database, password: &str, keyfile: Option<Vec<u8>>, extra: Option<&[u8]>) -> Result<Vec<u8>, String> {
    let mut keyfile = keyfile;
    if let Some(e) = extra {
        keyfile = Some(match keyfile {
            Some(mut k) => { k.extend_from_slice(e); k }
            None => e.to_vec(),
        });
    }
    let composite = composite_candidates(password, keyfile, None)[0];
    let master_seed = if db.master_seed.len() == 32 { db.master_seed.clone() } else { random_bytes(32) };
    let iv = if db.encryption_iv.len() == db.cipher.iv_len() { db.encryption_iv.clone() } else { random_bytes(db.cipher.iv_len()) };
    let transform_seed = if db.is_kdbx4() { Vec::new() } else if db.transform_seed.len() == 32 { db.transform_seed.clone() } else { random_bytes(32) };
    let transformed = if db.is_kdbx4() {
        transform(&db.kdf, &composite)?
    } else {
        aes_kdf(&composite, &transform_seed, db.transform_rounds.max(1)).map_err(|e| e.to_string())?
    };
    let master_key = sha256(&[&master_seed, &transformed]);

    if db.is_kdbx4() {
        let inner_key = if db.inner_stream_key.len() == 32 { db.inner_stream_key.clone() } else { random_bytes(32) };
        let mut stream = ProtectedStream::new(db.inner_random_stream, &inner_key);
        let xml = xml::dump_database(db, &mut stream);
        let mut payload = dump_inner_header(db, &inner_key);
        payload.extend_from_slice(xml.as_bytes());
        let compressed = compress(&payload, db.compression)?;
        let encrypted = db.cipher.encrypt(&master_key, &iv, &compressed)?;
        let hmac_key = sha512(&[&master_seed, &transformed, &[1u8]]);
        let block_stream = write_hmac_blocks(&encrypted, &hmac_key);
        let mut header = dump_header_4(db, &master_seed, &iv, &db.kdf.variant_dict());
        let header_hmac_key = sha512(&[&u64::MAX.to_le_bytes(), &hmac_key]);
        let header_hmac = hmac_sha256(&header_hmac_key, &[&header]);
        let header_hash = sha256(&[&header]);
        header.extend_from_slice(&header_hash);
        header.extend_from_slice(&header_hmac);
        header.extend_from_slice(&block_stream);
        Ok(header)
    } else {
        let protected_key = if db.protected_stream_key.len() == 32 { db.protected_stream_key.clone() } else { random_bytes(32) };
        let mut stream = ProtectedStream::kdbx3_key(db.inner_random_stream, &protected_key);
        let xml = xml::dump_database(db, &mut stream);
        let compressed = compress(xml.as_bytes(), db.compression)?;
        let mut plaintext = if db.stream_start_bytes.len() == 32 {
            db.stream_start_bytes.clone()
        } else {
            random_bytes(32)
        };
        plaintext.extend_from_slice(&write_hashed_blocks(&compressed));
        let encrypted = db.cipher.encrypt(&master_key, &iv, &plaintext)?;
        let mut out = dump_header_3(db, &master_seed, &iv, &transform_seed);
        out.extend_from_slice(&encrypted);
        Ok(out)
    }
}

/// Validate the key without loading the whole XML tree.
pub fn verify_key(data: &[u8], password: &str, keyfile: Option<Vec<u8>>) -> bool {
    open(data, password, keyfile).is_ok()
}

#[allow(dead_code)]
pub fn variant_type_name(value: &VariantValue) -> &'static str {
    match value {
        VariantValue::U32(_) => "u32",
        VariantValue::U64(_) => "u64",
        VariantValue::I32(_) => "i32",
        VariantValue::I64(_) => "i64",
        VariantValue::Bool(_) => "bool",
        VariantValue::Bytes(_) => "bytes",
        VariantValue::Str(_) => "string",
    }
}
