use aes::cipher::generic_array::GenericArray;
use aes::cipher::{BlockEncrypt, KeyInit, KeyIvInit, StreamCipher};
use aes::Aes256;
use cbc::cipher::block_padding::Pkcs7;
use cbc::cipher::{BlockDecryptMut, BlockEncryptMut};
use cbc::{Decryptor, Encryptor};
use hmac::{Hmac, Mac};
use sha2::{Digest, Sha256, Sha512};
use thiserror::Error;

type AesCbcEnc = Encryptor<Aes256>;
type AesCbcDec = Decryptor<Aes256>;
type TwofishCbcEnc = Encryptor<twofish::Twofish>;
type TwofishCbcDec = Decryptor<twofish::Twofish>;
type HmacSha256 = Hmac<Sha256>;

pub const CIPHER_AES: &str = "31c1f2e6bf714350be5805216afc5aff";
pub const CIPHER_CHACHA20: &str = "d6038a2b8b6f4cb5a524339a31dbb59a";
pub const CIPHER_TWOFISH: &str = "ad68f29f576f4bb9a36ad47af965346c";

pub const KDF_AES: &str = "7c02bb8279a74ac0927d114a00648238";
pub const KDF_AES_KDBX3: &str = "c9d9f39a628a4460bf740d08c18a4fea";
pub const KDF_ARGON2D: &str = "ef636ddf8c29444b91f7a9a403e30a0c";
pub const KDF_ARGON2ID: &str = "9e298b1956db4773b23dfc3ec6f0a1e6";

#[derive(Debug, Error)]
pub enum CryptoError {
    #[error("invalid key or IV length")]
    InvalidLength,
    #[error("invalid padding")]
    Padding,
    #[error("argon2: {0}")]
    Argon2(String),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OuterCipher {
    Aes256Cbc,
    ChaCha20,
    TwofishCbc,
}

impl OuterCipher {
    pub fn from_uuid(bytes: &[u8]) -> Result<Self, CryptoError> {
        match hex::encode(bytes).as_str() {
            CIPHER_AES => Ok(Self::Aes256Cbc),
            CIPHER_CHACHA20 => Ok(Self::ChaCha20),
            CIPHER_TWOFISH => Ok(Self::TwofishCbc),
            _ => Err(CryptoError::InvalidLength),
        }
    }

    pub fn uuid(&self) -> [u8; 16] {
        let s = match self {
            Self::Aes256Cbc => CIPHER_AES,
            Self::ChaCha20 => CIPHER_CHACHA20,
            Self::TwofishCbc => CIPHER_TWOFISH,
        };
        hex::decode(s).unwrap().try_into().unwrap()
    }

    pub fn iv_len(&self) -> usize {
        match self {
            Self::ChaCha20 => 12,
            _ => 16,
        }
    }

    pub fn name(&self) -> &'static str {
        match self {
            Self::Aes256Cbc => "AES-256-CBC",
            Self::ChaCha20 => "ChaCha20",
            Self::TwofishCbc => "Twofish-256-CBC",
        }
    }

    pub fn decrypt(self, key: &[u8], iv: &[u8], data: &[u8]) -> Result<Vec<u8>, CryptoError> {
        match self {
            Self::Aes256Cbc => AesCbcDec::new(key.into(), iv.into())
                .decrypt_padded_vec_mut::<Pkcs7>(data)
                .map_err(|_| CryptoError::Padding),
            Self::TwofishCbc => TwofishCbcDec::new(key.into(), iv.into())
                .decrypt_padded_vec_mut::<Pkcs7>(data)
                .map_err(|_| CryptoError::Padding),
            Self::ChaCha20 => {
                if key.len() != 32 || iv.len() != 12 {
                    return Err(CryptoError::InvalidLength);
                }
                let mut buf = data.to_vec();
                chacha20::ChaCha20::new(GenericArray::from_slice(key), GenericArray::from_slice(iv))
                    .apply_keystream(&mut buf);
                Ok(buf)
            }
        }
    }

    pub fn encrypt(self, key: &[u8], iv: &[u8], data: &[u8]) -> Result<Vec<u8>, CryptoError> {
        match self {
            Self::Aes256Cbc => Ok(AesCbcEnc::new(key.into(), iv.into())
                .encrypt_padded_vec_mut::<Pkcs7>(data)),
            Self::TwofishCbc => Ok(TwofishCbcEnc::new(key.into(), iv.into())
                .encrypt_padded_vec_mut::<Pkcs7>(data)),
            Self::ChaCha20 => {
                if key.len() != 32 || iv.len() != 12 {
                    return Err(CryptoError::InvalidLength);
                }
                let mut buf = data.to_vec();
                chacha20::ChaCha20::new(GenericArray::from_slice(key), GenericArray::from_slice(iv))
                    .apply_keystream(&mut buf);
                Ok(buf)
            }
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum InnerCipherKind {
    None,
    ArcFourVariant,
    Salsa20,
    ChaCha20,
}

impl InnerCipherKind {
    pub fn from_u32(v: u32) -> Result<Self, CryptoError> {
        match v {
            0 => Ok(Self::None),
            1 => Ok(Self::ArcFourVariant),
            2 => Ok(Self::Salsa20),
            3 => Ok(Self::ChaCha20),
            _ => Err(CryptoError::InvalidLength),
        }
    }

    pub fn as_u32(self) -> u32 {
        match self {
            Self::None => 0,
            Self::ArcFourVariant => 1,
            Self::Salsa20 => 2,
            Self::ChaCha20 => 3,
        }
    }
}

/// Stream cipher used to obfuscate protected XML values.
pub struct ProtectedStream {
    kind: InnerCipherKind,
    salsa: Option<salsa20::Salsa20>,
    chacha: Option<chacha20::ChaCha20>,
    rc4: Option<Rc4Variant>,
}

struct Rc4Variant {
    s: [u8; 256],
    i: u8,
    j: u8,
}

impl Rc4Variant {
    fn new(key: &[u8]) -> Self {
        let mut s = [0u8; 256];
        for (idx, slot) in s.iter_mut().enumerate() {
            *slot = idx as u8;
        }
        let mut j: u8 = 0;
        for i in 0..256 {
            j = j
                .wrapping_add(s[i])
                .wrapping_add(key[i % key.len()]);
            s.swap(i, j as usize);
        }
        let mut out = Self { s, i: 0, j: 0 };
        let mut sink = [0u8; 768];
        out.apply(&mut sink);
        out
    }

    fn apply(&mut self, data: &mut [u8]) {
        for b in data {
            self.i = self.i.wrapping_add(1);
            self.j = self.j.wrapping_add(self.s[self.i as usize]);
            self.s.swap(self.i as usize, self.j as usize);
            let k = self.s[(self.s[self.i as usize].wrapping_add(self.s[self.j as usize])) as usize];
            *b ^= k;
        }
    }
}

impl ProtectedStream {
    pub fn new(kind: InnerCipherKind, key: &[u8]) -> Self {
        match kind {
            InnerCipherKind::None => Self {
                kind,
                salsa: None,
                chacha: None,
                rc4: None,
            },
            InnerCipherKind::Salsa20 => {
                // Both KDBX3 and KDBX4 hash the stream key with SHA-256 before
                // using it as the Salsa20 key.
                let hash = Sha256::digest(key);
                let iv = [0xE8, 0x30, 0x09, 0x4B, 0x97, 0x20, 0x5D, 0x2A];
                Self {
                    kind,
                    salsa: Some(salsa20::Salsa20::new(
                        GenericArray::from_slice(&hash),
                        GenericArray::from_slice(&iv),
                    )),
                    chacha: None,
                    rc4: None,
                }
            }
            InnerCipherKind::ChaCha20 => {
                let hash = Sha512::digest(key);
                let k = GenericArray::from_slice(&hash[0..32]);
                let nonce = GenericArray::from_slice(&hash[32..44]);
                Self {
                    kind,
                    salsa: None,
                    chacha: Some(chacha20::ChaCha20::new(k, nonce)),
                    rc4: None,
                }
            }
            InnerCipherKind::ArcFourVariant => Self {
                kind,
                salsa: None,
                chacha: None,
                rc4: Some(Rc4Variant::new(key)),
            },
        }
    }

    /// KDBX3 header field 8 is the protected-stream key; `new` performs the
    /// cipher-specific hashing for both KDBX3 and KDBX4.
    pub fn kdbx3_key(kind: InnerCipherKind, protected_stream_key: &[u8]) -> Self {
        Self::new(kind, protected_stream_key)
    }

    pub fn kind(&self) -> InnerCipherKind {
        self.kind
    }

    pub fn xor(&mut self, data: &mut [u8]) {
        match self.kind {
            InnerCipherKind::None => {}
            InnerCipherKind::Salsa20 => {
                if let Some(c) = &mut self.salsa {
                    c.apply_keystream(data);
                }
            }
            InnerCipherKind::ChaCha20 => {
                if let Some(c) = &mut self.chacha {
                    c.apply_keystream(data);
                }
            }
            InnerCipherKind::ArcFourVariant => {
                if let Some(c) = &mut self.rc4 {
                    c.apply(data);
                }
            }
        }
    }
}

pub fn sha256(parts: &[&[u8]]) -> [u8; 32] {
    let mut h = Sha256::new();
    for p in parts {
        h.update(p);
    }
    h.finalize().into()
}

pub fn sha512(parts: &[&[u8]]) -> [u8; 64] {
    let mut h = Sha512::new();
    for p in parts {
        h.update(p);
    }
    h.finalize().into()
}

pub fn hmac_sha256(key: &[u8], parts: &[&[u8]]) -> [u8; 32] {
    let mut mac = <HmacSha256 as hmac::Mac>::new_from_slice(key).expect("hmac accepts any key length");
    for p in parts {
        mac.update(p);
    }
    Mac::finalize(mac).into_bytes().into()
}

/// AES-KDF used by KDBX3 and optionally KDBX4.
pub fn aes_kdf(composite: &[u8], seed: &[u8], rounds: u64) -> Result<[u8; 32], CryptoError> {
    let cipher = Aes256::new_from_slice(seed).map_err(|_| CryptoError::InvalidLength)?;
    let mut b1 = [0u8; 16];
    let mut b2 = [0u8; 16];
    b1.copy_from_slice(&composite[..16]);
    b2.copy_from_slice(&composite[16..32]);
    for _ in 0..rounds {
        cipher.encrypt_block(GenericArray::from_mut_slice(&mut b1));
        cipher.encrypt_block(GenericArray::from_mut_slice(&mut b2));
    }
    Ok(sha256(&[&b1, &b2]))
}

pub fn argon2_kdf(
    composite: &[u8],
    salt: &[u8],
    algorithm: argon2::Algorithm,
    version: argon2::Version,
    memory_bytes: u64,
    iterations: u64,
    parallelism: u32,
) -> Result<[u8; 32], CryptoError> {
    let params = argon2::Params::new(
        (memory_bytes / 1024).max(8).min(u32::MAX as u64) as u32,
        iterations.max(1).min(u32::MAX as u64) as u32,
        parallelism.max(1),
        Some(32),
    )
    .map_err(|e| CryptoError::Argon2(e.to_string()))?;
    let kdf = argon2::Argon2::new(algorithm, version, params);
    let mut out = [0u8; 32];
    kdf.hash_password_into(composite, salt, &mut out)
        .map_err(|e| CryptoError::Argon2(e.to_string()))?;
    Ok(out)
}

impl From<CryptoError> for String {
    fn from(value: CryptoError) -> Self {
        value.to_string()
    }
}

pub fn random_bytes(len: usize) -> Vec<u8> {
    use rand::RngCore;
    let mut v = vec![0u8; len];
    rand::thread_rng().fill_bytes(&mut v);
    v
}
