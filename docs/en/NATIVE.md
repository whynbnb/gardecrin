# Native Platform Integration

[简体中文](../zh-CN/NATIVE.md) | **English**

MethodChannel name: `dev.gardecrin/biometric`

| Method | Description |
| --- | --- |
| `isAvailable` | Whether biometric/system authentication is available |
| `authenticate(reason)` | Shows the system authentication UI and returns bool (used to confirm enabling biometry, etc.) |
| `storeSecret(secret)` | Stores the master password in system secure storage after authentication |
| `loadSecret()` | Performs system authentication itself and returns the stored master password after a single verification |
| `hasSecret` | Whether a master password is stored |
| `deleteSecret` | Deletes the stored master password |

## macOS / iOS

Files: `macos/Runner/BiometricPlugin.swift`, `ios/Runner/BiometricPlugin.swift`

- `LAContext.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics)`
- Keychain items use `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` + `.biometryCurrentSet`
- Changing biometric enrollment automatically invalidates the stored master password
- iOS requires `NSFaceIDUsageDescription` (already configured in Info.plist)

Registration:
- macOS: `MainFlutterWindow.swift`
- iOS: `AppDelegate.swift` in `didInitializeImplicitFlutterEngine`

## Android

File: `android/app/src/main/kotlin/me/whynbnb/gardecrin/MainActivity.kt`

- `BiometricPrompt` + `BiometricManager`
- An RSA key pair is stored in AndroidKeyStore with `setUserAuthenticationRequired(true)` and
  `setInvalidatedByBiometricEnrollment(true)`
- The ciphertext is stored in SharedPreferences; decryption uses `BiometricPrompt.CryptoObject` for a single prompt
- `minSdk >= 28`

## Windows

File: `windows/runner/biometric_plugin.cpp`

- `UserConsentVerifier::RequestVerificationAsync` (Windows Hello)
- `PasswordVault` (Credential Manager) stores the master password
- `loadSecret()` verifies through Windows Hello before returning the secret
- Registered in `FlutterWindow::OnCreate`

## Linux

File: `linux/runner/biometric_plugin.cc`

Linux has no single cross-desktop biometric API, so:

- Authentication prefers `pkexec` (polkit) and falls back to `fprintd-verify`
- Secure storage uses `secret-tool` (GNOME Keyring / Secret Service)
- `loadSecret()` verifies before reading the secret
- When components are missing, `isAvailable` returns false and the Dart layer hides biometric UI

Registered in `MyApplication::activate`.
