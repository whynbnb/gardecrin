# KDBX Compatibility

[简体中文](../zh-CN/FORMAT_SUPPORT.md) | **English**

## Supported formats

| Item | Support |
| --- | --- |
| KDBX 3.1 | Read/write |
| KDBX 4.0 / 4.1 | Read/write |
| AES-256-CBC | Read/write |
| ChaCha20 | Read/write |
| Twofish-256-CBC | Read/write |
| AES-KDF | Read/write (KDBX3 and KDBX4) |
| Argon2d / Argon2id | Read/write (KDBX4) |
| GZip compression | Read/write |
| Hashed block stream | Read/write |
| HMAC block stream | Read/write |
| Inner header | Read/write (including KDBX4 attachments) |
| Protected stream: Salsa20 / ChaCha20 / ARC4-variant | Read/write |
| Key files: XML v1/v2, 32-byte binary, 64-byte hex, generic files | Read; XML v2 generation |

## Fields and structures

- Group tree, icons (standard IDs and custom icon UUIDs), colors, tags, Notes.
- Standard and arbitrary custom entry fields; fields with `Protected="True"` are encrypted/decrypted through the inner stream.
- Times (Created / LastModificationTime / LastAccessTime / Expires / ExpiryTime / UsageCount).
- AutoType (Enabled, DataTransferObfuscation, DefaultSequence, Association).
- History: editing an entry keeps the old snapshot; merging keeps the newer version by LastModificationTime.
- DeletedObjects and recycle bin: deleting entries/groups writes DeletedObjects and moves them to the recycle bin.
- Attachments: KDBX4 uses inner header binary + `<Value Ref="n"/>`; KDBX3 uses inline base64.

## OTP

The following field combinations are detected automatically:

1. `otp` = `otpauth://totp/...` (KeePassXC convention)
2. `TOTP Seed` + `TOTP Settings`
3. `TimeOtp-Secret-Base32` + `TimeOtp-Length` + `TimeOtp-Period` (+ `TimeOtp-Algorithm`)

Supports SHA1 / SHA256 / SHA512, 6/8 digits, custom periods, and the Steam alphabet.

## Known boundaries

- KDBX 2.x is not supported.
- YubiKey challenge-response does not read/write KeePassXC's YubiKey metadata; Gardecrin uses an extra key component with the challenge stored in the local vault registry.
- KDBX4 files are always written as version 4.1; opening a 4.0 file and saving upgrades it to 4.1.
- KDBX3 output uses AES-KDF + Salsa20 inner stream for compatibility with older KeePass versions.
