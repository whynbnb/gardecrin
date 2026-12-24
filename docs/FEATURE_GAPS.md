# 与 KeePassXC 的功能差距

本文件跟踪 Gardecrin 相对 KeePassXC 的功能差距与实现状态。基线来自 KeePassXC 官网功能列表（2026）。

## 明确不做

- 浏览器集成、浏览器自动填充、passkeys、KeePassXC-Browser 协议
- Web 平台

## 已具备（KeePassXC 对应能力）

### 核心
- KDBX 3.1 / 4.x 读写、三种外层加密、三种 KDF、密钥文件
- 分组树、条目、自定义字段、protected 字段、回收站、历史版本
- 附件管理（添加、读取、保存到文件、删除）
- TOTP 三种字段约定、Steam、SHA1/256/512
- 数据库合并、CSV 导入、CSV/HTML 文件导出、密码/短语生成器与强度评估

### 报告与数据
- 数据库健康报告（弱/重复/空密码、过期、无用户名）
- 字段引用 `{REF:...}` 解析、条目图标（标准 + 自定义 PNG）
- 条目克隆、有效期、URL 打开、分组重命名/删除、条目移动
- 数据库维护（元数据编辑、另存为、生成密钥文件、完整性校验）
- 高级搜索（`title:` / `user:` / `url:` / `tag:` / `notes:` / `field:Key=Value`，多词 AND）

### 平台集成
- 多库管理（单活动会话）、原生生物识别
- 桌面基础 Auto-Type（键盘模拟）
- SSH Agent（从库附件加载/卸载密钥）
- YubiKey HMAC-SHA1 挑战响应解锁与当前库启用（额外密钥组件，固定挑战保存在本地库注册表）
- Secret Service 钥匙串同步（Linux，通过 secret-tool 客户端）
- KeeShare 分组导出/导入
- 命令行工具 `gardecrin-cli`（create/info/ls/show/add/generate/export/import-csv/merge）

## 差距与状态

| 功能 | 状态 | 说明 |
| --- | --- | --- |
| HIBP 在线泄露检查 | 未实现 | 需网络查询，涉及隐私权衡；可用离线健康报告替代 |
| Secret Service D-Bus provider | 部分 | 当前是客户端同步（secret-tool），不是作为 D-Bus 服务提供者 |
| 标签筛选 UI | 部分 | 编辑器可填标签，高级搜索支持 `tag:` 过滤；无独立标签芯片筛选页 |
| 报告统计细化 | 部分 | 有基础统计，无浏览器统计（浏览器集成明确不做） |
| 原生平台行为一致性 | 部分 | Windows/Linux `loadSecret()` 不在插件内强制认证，依赖 UI 层先调 `authenticate()` |
| YubiKey 与 KeePassXC 配置互通 | 部分 | 使用 Gardecrin 额外的硬件密钥组件与本地注册表存储挑战，不读取/写入 KeePassXC 的 YubiKey 元数据 |
| CSV 字段完整性 | 部分 | 导出标准列（Group/Title/UserName/Password/URL/Notes）；不包含 TOTP、自定义字段与附件 |

每项实现完成后以独立提交记录，并更新本表状态。
