import 'package:flutter/services.dart';

/// Thin Dart wrapper around the native biometric/secure-storage channel.
/// The secret is only ever returned after a successful platform authentication.
class Biometric {
  static const MethodChannel _channel = MethodChannel('dev.gardecrin/biometric');

  Future<bool> get isAvailable async {
    final value = await _channel.invokeMethod<bool>('isAvailable');
    return value ?? false;
  }

  Future<bool> authenticate(String reason) async {
    final value = await _channel.invokeMethod<bool>('authenticate', {'reason': reason});
    return value ?? false;
  }

  Future<void> storeSecret(String secret) async {
    await _channel.invokeMethod('storeSecret', {'secret': secret});
  }

  Future<String?> loadSecret() async {
    return await _channel.invokeMethod<String>('loadSecret');
  }

  Future<bool> get hasSecret async {
    return await _channel.invokeMethod<bool>('hasSecret') ?? false;
  }

  Future<void> deleteSecret() async {
    await _channel.invokeMethod('deleteSecret');
  }
}
