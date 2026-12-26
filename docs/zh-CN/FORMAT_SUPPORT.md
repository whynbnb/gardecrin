# KDBX 兼容性说明

[English](../en/FORMAT_SUPPORT.md) | **简体中文**

## 已实现格式

| 项目 | 支持情况 |
| --- | --- |
| KDBX 3.1 | 读写 |
| KDBX 4.0 / 4.1 | 读写 |
| AES-256-CBC | 读写 |
| ChaCha20 | 读写 |
| Twofish-256-CBC | 读写 |
| AES-KDF | 读写（KDBX3 与 KDBX4） |
| Argon2d / Argon2id | 读写（KDBX4） |
| GZip 压缩 | 读写 |
| Hashed block stream | 读写 |
| HMAC block stream | 读写 |
| Inner header | 读写（包含 KDBX4 附件） |
| Protected stream: Salsa20 / ChaCha20 / ARC4-variant | 读写 |
| 密钥文件 XML v1/v2、32 字节二进制、64 字节十六进制、通用文件 | 读取；XML v2 生成 |

## 字段与结构

- 分组树、图标（标准 ID 与自定义图标 UUID）、颜色、标签、Notes。
- 条目标准字段与任意自定义字段；`Protected="True"` 字段使用 inner stream 加解密。
- Times（Created / LastModificationTime / LastAccessTime / Expires / ExpiryTime / UsageCount）。
- AutoType（Enabled、DataTransferObfuscation、DefaultSequence、Association）。
- History：编辑条目时保留旧快照；合并时按 LastModificationTime 保留更新版本。
- DeletedObjects 与回收站：删除条目/分组时写入 DeletedObjects 并移入回收站。
- 附件：KDBX4 通过 inner header binary + `<Value Ref="n"/>`；KDBX3 内联 base64。

## OTP

自动识别以下字段组合：

1. `otp` = `otpauth://totp/...`（KeePassXC 约定）
2. `TOTP Seed` + `TOTP Settings`
3. `TimeOtp-Secret-Base32` + `TimeOtp-Length` + `TimeOtp-Period` (+ `TimeOtp-Algorithm`)

支持 SHA1 / SHA256 / SHA512、6/8 位、自定义周期、Steam 字母表。

## 已知边界

- KDBX 2.x 不支持。
- YubiKey challenge-response 不读写 KeePassXC 的 YubiKey 元数据；Gardecrin 使用额外密钥组件，挑战保存在本地密码库注册表中。
- 写出 KDBX4 时统一使用版本 4.1；读取 4.0 文件后保存会升级为 4.1。
- KDBX3 写出时使用 AES-KDF + Salsa20 inner stream，保持与旧版 KeePass 兼容。
