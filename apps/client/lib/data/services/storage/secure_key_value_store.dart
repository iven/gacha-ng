import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gacha/data/services/storage/key_value_store.dart';

/// [KeyValueStore] backed by platform secure storage with plugin defaults.
///
/// Never log stored values.
class SecureKeyValueStore implements KeyValueStore {
  const SecureKeyValueStore();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}
