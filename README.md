[简体中文](README.zh-CN.md) | **English**

<p align="center">
  <img src="assets/icon/gardecrin.png" alt="Gardecrin app icon" width="128" />
</p>

# Gardecrin

> Built with Vibe Coding (DeepSeek V4.1 Flash 1214 / OpenCode / HITL)

Gardecrin is a cross-platform password manager compatible with KeePass / KeePassXC `.kdbx` files. Rust owns all password and database logic; Flutter is responsible only for the UI.

## Highlights

- KeePass / KeePassXC-compatible `.kdbx` support (KDBX 3.1 / 4.x), with AES-256-CBC, ChaCha20, Twofish-256-CBC, and Argon2d, Argon2id, AES-KDF.
- Entries and groups, custom fields, history, recycle bin, attachments, TOTP, password generator, database merge, and CSV import/export.
- Multiple vaults with one unlocked vault at a time. Vault location is always chosen by the user, and native biometric unlock is available on desktop and mobile.
- Bundled `gardecrin-cli` for create/info/ls/show/add/generate/export/import-csv/merge.
- Platform integrations: SSH Agent, YubiKey challenge-response, Secret Service sync (Linux), and basic desktop Auto-Type.

## Not supported

- Web.
- Browser integration, browser autofill, passkeys, and the KeePassXC-Browser protocol.
- Online HIBP checks are not implemented; use the offline health report instead.

## Quick start

```bash
flutter pub get
flutter_rust_bridge_codegen generate   # 2.13.0
(cd rust && cargo test)
flutter analyze
flutter run -d macos                   # macOS / Windows / Linux / Android / iOS
```

## Documentation

Full details are maintained in English and Chinese under `docs/`:

- [Features and architecture](docs/en/FEATURES.md) ([中文](docs/zh-CN/FEATURES.md))
- [KDBX format support](docs/en/FORMAT_SUPPORT.md) ([中文](docs/zh-CN/FORMAT_SUPPORT.md))
- [Native platform integration](docs/en/NATIVE.md) ([中文](docs/zh-CN/NATIVE.md))
- [Feature gaps vs. KeePassXC](docs/en/FEATURE_GAPS.md) ([中文](docs/zh-CN/FEATURE_GAPS.md))

## License

Gardecrin is free software licensed under the GNU General Public License v3.0 (GPL-3.0). See [LICENSE](LICENSE).
