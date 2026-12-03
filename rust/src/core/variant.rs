use std::collections::BTreeMap;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum VariantValue {
    U32(u32),
    U64(u64),
    I32(i32),
    I64(i64),
    Bool(bool),
    Bytes(Vec<u8>),
    Str(String),
}

pub type VariantDict = BTreeMap<String, VariantValue>;

const VERSION: u16 = 0x0100;
const TYPE_U32: u8 = 0x04;
const TYPE_U64: u8 = 0x05;
const TYPE_BOOL: u8 = 0x08;
const TYPE_I32: u8 = 0x0c;
const TYPE_I64: u8 = 0x0d;
const TYPE_STR: u8 = 0x18;
const TYPE_BYTES: u8 = 0x42;

pub fn parse(data: &[u8]) -> Result<VariantDict, String> {
    if data.len() < 3 {
        return Err("variant dictionary too short".into());
    }
    let version = u16::from_le_bytes([data[0], data[1]]);
    if version != VERSION {
        return Err(format!("unsupported variant dictionary version {version:#x}"));
    }
    let mut pos = 2usize;
    let mut out = VariantDict::new();
    while pos < data.len() {
        let kind = data[pos];
        pos += 1;
        if kind == 0 {
            return Ok(out);
        }
        let key = read_len_prefixed(data, &mut pos)?;
        let key = String::from_utf8_lossy(&key).into_owned();
        let raw = read_len_prefixed(data, &mut pos)?;
        let value = match kind {
            TYPE_U32 => VariantValue::U32(u32::from_le_bytes(read_array::<4>(&raw)?)),
            TYPE_U64 => VariantValue::U64(u64::from_le_bytes(read_array::<8>(&raw)?)),
            TYPE_BOOL => VariantValue::Bool(raw.first() == Some(&1)),
            TYPE_I32 => VariantValue::I32(i32::from_le_bytes(read_array::<4>(&raw)?)),
            TYPE_I64 => VariantValue::I64(i64::from_le_bytes(read_array::<8>(&raw)?)),
            TYPE_STR => VariantValue::Str(String::from_utf8_lossy(&raw).into_owned()),
            TYPE_BYTES => VariantValue::Bytes(raw),
            _ => return Err(format!("unknown variant dictionary type {kind:#x}")),
        };
        out.insert(key, value);
    }
    Ok(out)
}

pub fn dump(dict: &VariantDict) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&VERSION.to_le_bytes());
    for (key, value) in dict {
        let (kind, raw): (u8, Vec<u8>) = match value {
            VariantValue::U32(v) => (TYPE_U32, v.to_le_bytes().to_vec()),
            VariantValue::U64(v) => (TYPE_U64, v.to_le_bytes().to_vec()),
            VariantValue::I32(v) => (TYPE_I32, v.to_le_bytes().to_vec()),
            VariantValue::I64(v) => (TYPE_I64, v.to_le_bytes().to_vec()),
            VariantValue::Bool(v) => (TYPE_BOOL, vec![u8::from(*v)]),
            VariantValue::Bytes(v) => (TYPE_BYTES, v.clone()),
            VariantValue::Str(v) => (TYPE_STR, v.as_bytes().to_vec()),
        };
        out.push(kind);
        out.extend_from_slice(&(key.len() as u32).to_le_bytes());
        out.extend_from_slice(key.as_bytes());
        out.extend_from_slice(&(raw.len() as u32).to_le_bytes());
        out.extend_from_slice(&raw);
    }
    out.push(0);
    out
}

pub fn bytes(dict: &VariantDict, key: &str) -> Option<Vec<u8>> {
    match dict.get(key) {
        Some(VariantValue::Bytes(v)) => Some(v.clone()),
        Some(VariantValue::Str(v)) => Some(v.as_bytes().to_vec()),
        _ => None,
    }
}

pub fn u64v(dict: &VariantDict, key: &str) -> Option<u64> {
    match dict.get(key) {
        Some(VariantValue::U64(v)) => Some(*v),
        Some(VariantValue::U32(v)) => Some(*v as u64),
        Some(VariantValue::I64(v)) => Some(*v as u64),
        Some(VariantValue::I32(v)) => Some(*v as u64),
        _ => None,
    }
}

fn read_len_prefixed(data: &[u8], pos: &mut usize) -> Result<Vec<u8>, String> {
    if *pos + 4 > data.len() {
        return Err("unexpected end of variant dictionary".into());
    }
    let len = u32::from_le_bytes(data[*pos..*pos + 4].try_into().unwrap()) as usize;
    *pos += 4;
    if *pos + len > data.len() {
        return Err("unexpected end of variant dictionary value".into());
    }
    let out = data[*pos..*pos + len].to_vec();
    *pos += len;
    Ok(out)
}

fn read_array<const N: usize>(data: &[u8]) -> Result<[u8; N], String> {
    data.try_into().map_err(|_| "invalid value length".into())
}
