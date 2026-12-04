# Gardecrin

跨平台密码管理器，核心逻辑全部由 Rust 实现，Flutter 只负责显示与交互。

- 兼容 KeePass / KeePassXC 的 `.kdbx` 文件（KDBX 3.1 与 KDBX 4.x）。
- 支持 AES-256-CBC、ChaCha20、Twofish-256-CBC；Argon2d、Argon2id、AES-KDF。
- 支持密码 + 密钥文件（XML v2 / 32 字节二进制 / 通用文件哈希）。
- 支持分组树、条目、自定义字段、历史版本、回收站、附件、自动类型配置、TOTP。
- 支持合并、CSV 导出、主密码修改、密码/短语生成与强度评估。
- 多密码库管理：可注册多个库、随时切换；**一次只解锁一个库**，切换时自动关闭当前库。
- 密码库文件位置完全由用户选择，应用不提供也不假设任何默认数据库目录。
- 桌面三栏布局，移动端分页布局；各平台原生生物识别解锁。
- 不支持 Web。

## 目录结构

```
.
├── rust/                       Rust 核心（KDBX 编解码、密码学、会话、TOTP、生成器）
│   ├── src/api.rs              flutter_rust_bridge API 边界
│   ├── src/core/               纯 Rust 逻辑
│   └── tests/kdbx.rs           往返与交叉兼容测试
├── lib/                        Flutter UI
│   ├── src/rust/               生成后的 Dart 绑定
│   ├── src/screens/            桌面 / 移动 / 解锁页面
│   ├── src/platform/           平台通道封装（含 vault_registry 多库索引）
│   └── src/widgets/            通用控件、编辑器、生成器、库切换
├── macos/, ios/                Swift 生物识别 + Keychain
├── android/                    Kotlin BiometricPrompt + AndroidKeyStore
├── windows/                    C++/WinRT Hello + Credential Manager
└── linux/                      polkit / fprintd + Secret Service
```

## 数据边界

- Rust 拥有全部明文状态：主密码、派生密钥、条目字段、附件。
- Dart 侧只持有 DTO 副本；锁定后调用 `close_all_databases()`，会话字典被清空。
- 生物识别只用于保护**主密码的存储与读取**；真正的解密始终在 Rust 内完成。
- 已注册库的索引（路径、名称、密钥文件路径）保存在系统应用支持目录的 `vaults.json`，不含任何密码；库文件本身始终位于用户显式选择的位置。

## 构建

```bash
flutter pub get
flutter_rust_bridge_codegen generate
cd rust && cargo test && cd ..
flutter analyze
flutter build macos --debug
flutter build ios --debug --no-codesign
flutter build apk --debug
# Windows / Linux 在对应平台执行
flutter build windows --debug
flutter build linux --debug
```

生成绑定需要 `flutter_rust_bridge_codegen 2.13.0`。

## 平台说明

见 `docs/NATIVE.md` 与 `docs/FORMAT_SUPPORT.md`。

## 测试

`rust/tests/kdbx.rs` 包含：

- KDBX4 Argon2id/AES、Argon2d/ChaCha20、AES-KDF/Twofish 往返测试；
- KDBX3 AES-KDF 往返测试；
- 使用 `keepass-rs` 作为独立实现读取本程序写出的 KDBX4 文件；
- RFC 6238 TOTP 向量；
- XML v2 密钥文件解析。
