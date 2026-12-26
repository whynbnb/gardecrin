# Features and Architecture

[简体中文](../zh-CN/FEATURES.md) | **English**

## Core capabilities

- **Format**: KDBX 3.1 / 4.0 / 4.1 read/write; AES-256-CBC, ChaCha20, Twofish-256-CBC; AES-KDF, Argon2d, Argon2id; GZip, hashed/HMAC block streams; Salsa20/ChaCha20/ARC4 protected stream.
- **Data**: group tree, entries, standard and custom fields (including protected), tags, icon IDs, colors, timestamps, recycle bin, history snapshots, attachments, AutoType data (read/write only).
- **TOTP**: `otp=otpauth://`, KeePass legacy `TOTP Seed`, KeePassXC `TimeOtp-*`; SHA1/SHA256/SHA512, 6/8 digits, custom period, Steam.
- **Operations**: CRUD, search, group filtering, history viewing and restoration, attachment add/delete/save to file, merge, CSV export, master password change, keyfile generation and use, password/passphrase generator and strength estimation.
- **Multiple vaults**: the registry stores a vault path index (without passwords); only one vault is unlocked at a time, and switching closes the current vault.
- **Platforms**: three-pane desktop / tabbed mobile; native biometrics + secure storage on macOS/iOS/Android/Windows/Linux.
- **Integrations**: SSH Agent (load/unload private keys from vault attachments), YubiKey HMAC-SHA1 challenge-response unlock, FreeDesktop Secret Service keyring sync (Linux), basic desktop Auto-Type.
- **CLI**: `gardecrin-cli` provides create/info/ls/show/add/generate/export/import-csv/merge.

## Data boundaries

- Rust owns all plaintext state: master password, derived keys, entry fields, and attachments.
- Dart only holds DTO copies; locking calls `close_all_databases()` and clears the session map.
- Biometrics only protect storing and reading the master password; decryption always happens inside Rust.
- The vault registry `vaults.json` lives in the system application support directory and stores only path/name/keyfile path/last opened time, never passwords; vault files always stay at locations explicitly chosen by the user.

## Directory structure

```
rust/                  Rust core (KDBX codec, crypto, sessions, TOTP, generator)
  src/api.rs           flutter_rust_bridge API boundary
  src/core/            Pure Rust logic
  tests/               Format round-trip, session, and CRUD tests
lib/                   Flutter UI
  src/rust/            Generated Dart bindings
  src/screens/         Desktop / mobile / unlock screens
  src/platform/        Platform channels and vault registry
  src/widgets/         Detail, editor, generator, history, vault switch, etc.
macos/, ios/           Swift biometrics + Keychain
android/               Kotlin BiometricPrompt + AndroidKeyStore
windows/               C++/WinRT Hello + Credential Manager
linux/                 polkit / fprintd + Secret Service
```

## Tests

- `rust/tests/kdbx.rs`: KDBX4 round-trips for three KDF/cipher combinations, KDBX3 round-trip, cross-read with the `keepass` crate, TOTP RFC vectors, XML v2 keyfile.
- `rust/tests/session.rs`: session ID usability, empty-password vault, vault creation.
- `rust/tests/crud.rs`: history restore preserves the old state, entry CRUD and group rename/delete, attachment round-trip.
- `integration_test/simple_test.dart`: Flutter startup and unlock screen rendering.
