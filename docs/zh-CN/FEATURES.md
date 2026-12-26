# 功能清单与架构

[English](../en/FEATURES.md) | **简体中文**

## 核心能力

- **格式**：KDBX 3.1 / 4.0 / 4.1 读写；AES-256-CBC、ChaCha20、Twofish-256-CBC；AES-KDF、Argon2d、Argon2id；GZip、hashed/HMAC 块流；Salsa20/ChaCha20/ARC4 保护流。
- **数据**：分组树、条目、标准字段与自定义字段（含 protected）、标签、图标 ID、颜色、时间、回收站、历史快照、附件、AutoType 数据（仅读写）。
- **TOTP**：`otp=otpauth://`、KeePass legacy `TOTP Seed`、KeePassXC `TimeOtp-*`；SHA1/SHA256/SHA512、6/8 位、自定义周期、Steam。
- **操作**：CRUD、搜索、分组过滤、历史查看与恢复、附件增删与落地保存、合并、CSV 导出、主密码修改、密钥文件生成与使用、密码/短语生成与强度评估。
- **多库**：注册表保存库路径索引（不含密码），一次只解锁一个库，切换时关闭当前库。
- **平台**：桌面三栏 / 移动分页；macOS/iOS/Android/Windows/Linux 原生生物识别 + 安全存储。
- **集成**：SSH Agent（加载/卸载库中私钥）、YubiKey HMAC-SHA1 挑战响应解锁、FreeDesktop Secret Service 钥匙串同步（Linux）、桌面基础 Auto-Type。
- **CLI**：`gardecrin-cli` 提供 create/info/ls/show/add/generate/export/import-csv/merge。

## 数据边界

- Rust 拥有全部明文状态：主密码、派生密钥、条目字段、附件。
- Dart 侧只持有 DTO 副本；锁定后调用 `close_all_databases()`，会话字典清空。
- 生物识别只保护主密码的存储与读取；解密始终在 Rust 内完成。
- 库注册表 `vaults.json` 位于系统应用支持目录，仅含路径/名称/密钥文件路径/最近打开时间，不含密码；库文件始终位于用户显式选择的位置。

## 目录结构

```
rust/                  Rust 核心（KDBX 编解码、密码学、会话、TOTP、生成器）
  src/api.rs           flutter_rust_bridge API 边界
  src/core/            纯 Rust 逻辑
  tests/               格式往返、会话与 CRUD 测试
lib/                   Flutter UI
  src/rust/            生成的 Dart 绑定
  src/screens/         桌面 / 移动 / 解锁页面
  src/platform/        平台通道与库注册表
  src/widgets/         详情、编辑器、生成器、历史、库切换等
macos/, ios/           Swift 生物识别 + Keychain
android/               Kotlin BiometricPrompt + AndroidKeyStore
windows/               C++/WinRT Hello + Credential Manager
linux/                 polkit / fprintd + Secret Service
```

## 测试

- `rust/tests/kdbx.rs`：KDBX4 三组 KDF/Cipher 往返、KDBX3 往返、`keepass` crate 交叉读取、TOTP RFC 向量、XML v2 密钥文件。
- `rust/tests/session.rs`：会话 ID 可用性、空密码库、新建库。
- `rust/tests/crud.rs`：历史恢复保留旧状态、条目 CRUD 与分组重命名/删除、附件往返。
- `integration_test/simple_test.dart`：Flutter 启动与解锁页渲染。
