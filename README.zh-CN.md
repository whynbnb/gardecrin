[English](README.md) | **简体中文**

<p align="center">
  <img src="assets/icon/gardecrin.png" alt="Gardecrin 应用图标" width="128" />
</p>

# Gardecrin

> Vibe Coding而成（DeepSeek V4.1 Flash 1214 / OpenCode / HITL）

Gardecrin 是一款跨平台密码管理器，兼容 KeePass / KeePassXC 的 `.kdbx` 文件。所有密码学与数据库逻辑均由 Rust 实现，Flutter 仅负责界面显示与交互。

## 主要特性

- 兼容 KeePass / KeePassXC 的 `.kdbx` 文件（KDBX 3.1 / 4.x），支持 AES-256-CBC、ChaCha20、Twofish-256-CBC 与 Argon2d、Argon2id、AES-KDF。
- 支持条目与分组、自定义字段、历史版本、回收站、附件管理、TOTP、密码生成器、数据库合并与 CSV 导入导出。
- 多密码库管理，一次只解锁一个库；库文件位置完全由用户选择，桌面端与移动端均支持原生生物识别解锁。
- 附带 `gardecrin-cli` 命令行工具（create/info/ls/show/add/generate/export/import-csv/merge）。
- 平台集成：SSH Agent、YubiKey 挑战响应、Secret Service 钥匙串同步（Linux）以及桌面端基础 Auto-Type。

## 不支持

- Web 平台。
- 浏览器集成、浏览器自动填充、passkeys 与 KeePassXC-Browser 协议。
- 在线 HIBP 泄露检查未实现，可使用离线密码健康报告替代。

## 快速开始

```bash
flutter pub get
flutter_rust_bridge_codegen generate   # 需要 2.13.0
(cd rust && cargo test)
flutter analyze
flutter run -d macos                   # 或 windows / linux / android / ios
```

## 文档

完整说明在 `docs/` 下以英文和中文双语维护：

- [功能清单与架构](docs/zh-CN/FEATURES.md)（[English](docs/en/FEATURES.md)）
- [KDBX 兼容性说明](docs/zh-CN/FORMAT_SUPPORT.md)（[English](docs/en/FORMAT_SUPPORT.md)）
- [平台原生功能](docs/zh-CN/NATIVE.md)（[English](docs/en/NATIVE.md)）
- [与 KeePassXC 的功能差距](docs/zh-CN/FEATURE_GAPS.md)（[English](docs/en/FEATURE_GAPS.md)）

## 许可证

Gardecrin 是自由软件，基于 GNU General Public License v3.0（GPL-3.0）开源。详见 [LICENSE](LICENSE)。
