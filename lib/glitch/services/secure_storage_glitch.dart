import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureStorageGlitch {
  const SecureStorageGlitch(this._storage);

  final FlutterSecureStorage _storage;
  static const _channel = MethodChannel('glitch/secure_storage');
  bool get _macOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  Future<String?> read({required String key}) => _macOS
      ? _channel.invokeMethod<String>('read', {'key': key})
      : _storage.read(key: key);

  Future<void> write({required String key, required String? value}) => _macOS
      ? _channel.invokeMethod<void>('write', {'key': key, 'value': value})
      : _storage.write(key: key, value: value);

  Future<void> delete({required String key}) =>
      _macOS ? write(key: key, value: null) : _storage.delete(key: key);
}
