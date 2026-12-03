import Foundation
import FlutterMacOS
import LocalAuthentication
import Security

/// Native biometric gate + Keychain storage for Gardecrin.
/// Secrets are stored with `biometryCurrentSet` access control: adding or
/// removing a biometric identity invalidates the stored master password.
final class BiometricPlugin: NSObject, FlutterPlugin {
    private static let service = "dev.gardecrin.vault"
    private static let account = "master-password"

    static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "dev.gardecrin/biometric",
            binaryMessenger: registrar.messenger
        )
        let instance = BiometricPlugin()
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "isAvailable":
            var err: NSError?
            let ok = LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
            result(ok)
        case "hasSecret":
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: Self.service,
                kSecAttrAccount as String: Self.account,
                kSecReturnData as String: false,
                kSecMatchLimit as String: kSecMatchLimitOne,
            ]
            let status = SecItemCopyMatching(query as CFDictionary, nil)
            result(status == errSecSuccess)
        case "authenticate":
            let args = call.arguments as? [String: Any]
            let reason = args?["reason"] as? String ?? "验证身份以解锁密码库"
            let context = LAContext()
            context.localizedReason = reason
            context.localizedFallbackTitle = "使用密码"
            context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { ok, _ in
                DispatchQueue.main.async { result(ok) }
            }
        case "storeSecret":
            guard let secret = (call.arguments as? [String: Any])?["secret"] as? String else {
                result(FlutterError(code: "ARG", message: "secret missing", details: nil))
                return
            }
            result(Self.store(secret))
        case "loadSecret":
            result(Self.load())
        case "deleteSecret":
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: Self.service,
                kSecAttrAccount as String: Self.account,
            ]
            let status = SecItemDelete(query as CFDictionary)
            result(status == errSecSuccess || status == errSecItemNotFound)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private static func accessControl() -> SecAccessControl? {
        var flags: SecAccessControlCreateFlags = [.biometryCurrentSet]
        #if targetEnvironment(simulator)
        flags = [.userPresence]
        #endif
        return SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            flags,
            nil
        )
    }

    private static func store(_ secret: String) -> Bool {
        guard let access = accessControl(), let data = secret.data(using: .utf8) else { return false }
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(deleteQuery as CFDictionary)
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessControl as String: access,
            kSecValueData as String: data,
        ]
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    private static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
