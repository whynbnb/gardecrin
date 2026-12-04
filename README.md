# Gardecrin

跨平台密码管理器，核心逻辑全部由 Rust 实现，Flutter 只负责显示与交互。

- 兼容 KeePass / KeePassXC 的 `.kdbx` 文件（KDBX 3.1 / 4.x），支持 AES-256-CBC、ChaCha20、Twofish-256-CBC 与 Argon2d、Argon2id、AES-KDF。
- 支持条目/分组、自定义字段、历史版本、回收站、附件管理、TOTP、密码生成器、数据库合并与 CSV 导出。
- 多密码库管理，一次只解锁一个库；库文件位置完全由用户选择，各平台原生生物识别解锁。
- 不支持 Web。**不支持浏览器集成 / 浏览器自动填充 / passkeys / KeePassXC-Browser 协议**，也不支持 SSH Agent、Secret Service、YubiKey challenge-response、命令行界面、KeeShare。桌面端提供基础 Auto-Type（需系统辅助功能/输入权限）。
- SSH Agent、Secret Service、YubiKey challenge-response 等平台集成功能正在逐步补齐，见 `docs/FEATURE_GAPS.md`。
- 附带 `gardecrin-cli` 命令行工具（create/info/ls/show/add/generate/export/import-csv/merge）。

详细功能范围与兼容性见 `docs/FORMAT_SUPPORT.md`、`docs/FEATURES.md`、`docs/NATIVE.md`；持续差距跟踪见 `docs/FEATURE_GAPS.md`。

## 快速开始

```bash
flutter pub get
flutter_rust_bridge_codegen generate   # 需要 2.13.0
cd rust && cargo test && cd ..
flutter analyze
flutter run -d macos                   # 或 windows / linux / android / ios
```

## 文档

- `docs/FORMAT_SUPPORT.md` — KDBX 格式与密码学支持范围
- `docs/FEATURES.md` — 功能清单、数据边界、测试覆盖
- `docs/FEATURE_GAPS.md` — 与 KeePassXC 的功能差距及实现状态
- `docs/NATIVE.md` — 各平台生物识别与安全存储实现
