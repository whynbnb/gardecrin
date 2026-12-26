# 平台原生功能

[English](../en/NATIVE.md) | **简体中文**

MethodChannel 名称：`dev.gardecrin/biometric`

| 方法 | 说明 |
| --- | --- |
| `isAvailable` | 是否存在可用的生物识别/系统认证 |
| `authenticate(reason)` | 弹出系统认证界面，返回 bool（用于确认启用生物识别等流程） |
| `storeSecret(secret)` | 认证后把主密码存入系统安全存储 |
| `loadSecret()` | 在插件内完成系统认证，单次验证后返回已保存的主密码 |
| `hasSecret` | 是否已保存主密码 |
| `deleteSecret` | 删除保存的主密码 |

## macOS / iOS

文件：`macos/Runner/BiometricPlugin.swift`、`ios/Runner/BiometricPlugin.swift`

- `LAContext.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics)`
- Keychain 条目使用 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` + `.biometryCurrentSet`
- 生物识别信息变化会自动使已保存的主密码失效
- iOS 需要 `NSFaceIDUsageDescription`（已在 Info.plist 中配置）

注册位置：
- macOS：`MainFlutterWindow.swift`
- iOS：`AppDelegate.swift` 的 `didInitializeImplicitFlutterEngine`

## Android

文件：`android/app/src/main/kotlin/me/whynbnb/gardecrin/MainActivity.kt`

- `BiometricPrompt` + `BiometricManager`
- RSA 密钥对存于 AndroidKeyStore，`setUserAuthenticationRequired(true)`，
  `setInvalidatedByBiometricEnrollment(true)`
- 密文存于 SharedPreferences；解密时使用 `BiometricPrompt.CryptoObject`，一次验证即可解锁
- `minSdk >= 28`

## Windows

文件：`windows/runner/biometric_plugin.cpp`

- `UserConsentVerifier::RequestVerificationAsync`（Windows Hello）
- `PasswordVault`（凭据管理器）保存主密码
- `loadSecret()` 在读取密钥前先通过 Windows Hello 验证
- 注册于 `FlutterWindow::OnCreate`

## Linux

文件：`linux/runner/biometric_plugin.cc`

Linux 没有统一的跨平台生物识别 API，因此：

- 认证优先使用 `pkexec`（polkit），失败时尝试 `fprintd-verify`
- 安全存储使用 `secret-tool`（GNOME Keyring / Secret Service）
- `loadSecret()` 在读取密钥前先完成认证
- 组件缺失时 `isAvailable` 返回 false，Dart 层自动隐藏生物识别按钮

注册于 `MyApplication::activate`。
