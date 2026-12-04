# 与 KeePassXC 的功能差距

本文件跟踪 Gardecrin 相对 KeePassXC 的功能差距与实现状态。基线来自 KeePassXC 官网功能列表（2026）。

## 明确不做

以下功能不在项目范围内，README 已声明：

- 浏览器集成、浏览器自动填充、passkeys、KeePassXC-Browser 协议
- SSH Agent、FreeDesktop Secret Service
- YubiKey / OnlyKey challenge-response
- 命令行界面（keepassxc-cli 等价物）
- KeeShare、远程数据库同步
- HIBP 在线泄露检查
- Web 平台

## 已具备（KeePassXC 对应能力）

- KDBX 3.1 / 4.x 读写、三种外层加密、三种 KDF、密钥文件
- 分组树、条目、自定义字段、protected 字段、回收站、历史版本
- 附件管理（添加、读取、保存到文件、删除）
- TOTP 三种字段约定、Steam、SHA1/256/512
- 数据库合并、CSV 导入、CSV/HTML 文件导出、密码/短语生成器与强度评估
- 数据库健康报告（弱/重复/空密码、过期、无用户名）
- 字段引用 `{REF:...}` 解析、条目图标（标准 + 自定义 PNG）
- 条目克隆、有效期、URL 打开、分组重命名/删除、条目移动
- 数据库维护（元数据编辑、另存为、生成密钥文件、完整性校验）
- 高级搜索（`title:` / `user:` / `url:` / `tag:` / `notes:` / `field:Key=Value`，多词 AND）
- 桌面基础 Auto-Type（键盘模拟，需系统辅助功能权限）
- 多库管理（单活动会话）、原生生物识别

## 差距与状态

| 功能 | 状态 | 说明 |
| --- | --- | --- |
| XML 导出 | 未实现 | KeePassXC 支持未加密 XML 导出；当前有 CSV/HTML |
| 标签筛选 UI | 部分 | 编辑器可填标签，高级搜索支持 `tag:` 过滤；无独立标签芯片筛选页 |
| 数据库报告统计细化 | 部分 | 有基础统计，无 HIBP 与浏览器统计（见明确不做） |
| 测试覆盖扩展 | 持续 | 已覆盖格式往返、会话、CRUD、回收站、导入导出、报告、搜索、图标、字段引用 |
| 原生平台行为一致性 | 部分 | Windows/Linux 的 `loadSecret()` 不在插件内强制认证，依赖 UI 层先调 `authenticate()` |

每项实现完成后以独立提交记录，并更新本表状态。
