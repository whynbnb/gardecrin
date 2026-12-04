# 与 KeePassXC 的功能差距

本文件跟踪 Gardecrin 相对 KeePassXC 的功能差距与实现状态。基线来自 KeePassXC 官网功能列表（2026）。

## 明确不做

以下功能不在项目范围内，README 已声明：

- 浏览器集成、浏览器自动填充、passkeys、KeePassXC-Browser 协议
- Auto-Type（数据层保留字段读写，但不提供自动输入功能）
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
- 数据库合并、CSV 导出、密码/短语生成器与强度评估
- 多库管理（单活动会话）、原生生物识别

## 差距与状态

| 功能 | 状态 | 说明 |
| --- | --- | --- |
| CSV 导入 | 计划中 | KeePassXC 标准 `Group,Title,UserName,Password,URL,Notes` |
| XML / HTML 导出 | 计划中 | 当前只有 CSV 导出 |
| 数据库健康报告 | 计划中 | 弱密码、重复密码、过期条目、统计 |
| 字段引用 `{REF:...}` | 计划中 | 条目间字段引用解析 |
| 元数据编辑 | 计划中 | 库名、描述、默认用户名、回收站开关、历史限制 |
| 自定义图标 | 计划中 | 数据层已有解析/保存，缺 API 与 UI |
| 条目克隆、有效期、标签筛选、URL 打开 | 计划中 | KeePassXC 常见条目操作 |
| 另存为、数据库校验 | 计划中 | Rust API 已就绪，缺 UI 接线 |
| 高级搜索 | 计划中 | 正则、字段限定、布尔运算 |
| 回收站浏览/清空/还原 | 计划中 | 条目/分组删除已写入 DeletedObjects |
| 测试覆盖扩展 | 持续 | 当前测试集中在格式往返与基础 CRUD |

每项实现完成后以独立提交记录，并更新本表状态。
