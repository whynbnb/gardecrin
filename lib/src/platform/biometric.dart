import 'package:flutter/services.dart';

/// Thin Dart wrapper around the native biometric/secure-storage channel.
/// The secret is only ever returned after a successful platform authentication.
/// Platform failures are reported as "unavailable" rather than crashing the UI.
class Biometric {
  static const MethodChannel _channel = MethodChannel('dev.gardecrin/biometric');

  Future<bool> get isAvailable async {
    try {
      final value = await _channel.invokeMethod<bool>('isAvailable');
      return value ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> authenticate(String reason) async {
    try {
      final value = await _channel.invokeMethod<bool>('authenticate', {'reason': reason});
      return value ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> storeSecret(String secret) async {
    try {
      final ok = await _channel.invokeMethod<bool>('storeSecret', {'secret': secret});
      return ok ?? true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<String?> loadSecret() async {
    try {
      return await _channel.invokeMethod<String>('loadSecret');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> get hasSecret async {
    try {
      return await _channel.invokeMethod<bool>('hasSecret') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> deleteSecret() async {
    try {
      await _channel.invokeMethod('deleteSecret');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }
}
