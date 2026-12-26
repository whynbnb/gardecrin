# Feature Gaps vs. KeePassXC

[简体中文](../zh-CN/FEATURE_GAPS.md) | **English**

This document tracks Gardecrin's feature gaps and implementation status relative to KeePassXC. The baseline comes from the KeePassXC website feature list (2026).

## Explicitly out of scope

- Browser integration, browser autofill, passkeys, and the KeePassXC-Browser protocol
- Web platform

## Implemented (KeePassXC equivalents)

### Core
- KDBX 3.1 / 4.x read/write, three outer ciphers, three KDFs, key files
- Group tree, entries, custom fields, protected fields, recycle bin, history versions
- Attachment management (add, read, save to file, delete)
- Three TOTP field conventions, Steam, SHA1/256/512
- Database merge, CSV import, CSV/HTML file export, password/passphrase generator and strength estimation

### Reports and data
- Database health report (weak/reused/empty passwords, expired, missing username)
- Field reference `{REF:...}` resolution, entry icons (standard + custom PNG)
- Entry cloning, expiry, URL opening, group rename/delete, entry move
- Database maintenance (metadata editing, save as, keyfile generation, integrity verification)
- Advanced search (`title:` / `user:` / `url:` / `tag:` / `notes:` / `field:Key=Value`, multi-term AND)

### Platform integrations
- Multi-vault management (single active session), native biometrics (single verification with automatic unlock; `loadSecret()` enforces authentication in each platform plugin)
- Basic desktop Auto-Type (keyboard simulation)
- SSH Agent (load/unload keys from vault attachments)
- YubiKey HMAC-SHA1 challenge-response unlock and enablement for the current vault (extra key component; fixed challenge stored in the local vault registry)
- Secret Service keyring sync (Linux, via the secret-tool client)
- KeeShare group export/import
- CLI tool `gardecrin-cli` (create/info/ls/show/add/generate/export/import-csv/merge)

## Gaps and status

| Feature | Status | Notes |
| --- | --- | --- |
| HIBP online breach check | Not implemented | Requires network queries and raises privacy trade-offs; the offline health report is available instead |
| Secret Service D-Bus provider | Partial | Currently a client sync via secret-tool, not a D-Bus service provider |
| Tag filter UI | Partial | Tags can be edited in the editor and filtered with `tag:` in advanced search; no dedicated tag chip filter page |
| Report metrics detail | Partial | Basic statistics are available; no browser statistics (browser integration is explicitly out of scope) |
| YubiKey config interoperability with KeePassXC | Partial | Uses Gardecrin's extra hardware key component and local registry challenge storage; does not read/write KeePassXC's YubiKey metadata |
| CSV field completeness | Partial | Exports standard columns (Group/Title/UserName/Password/URL/Notes); excludes TOTP, custom fields, and attachments |

Each implemented item is recorded with an independent commit and this table is updated accordingly.
