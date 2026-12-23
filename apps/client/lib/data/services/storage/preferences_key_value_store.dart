import 'package:gacha/data/services/storage/key_value_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// [KeyValueStore] backed by shared preferences.
///
/// This store is not encrypted; keep credentials and other secrets in the
/// secure store. A new [SharedPreferencesAsync] is created per operation so the
/// store does not require a platform instance at construction time.
class PreferencesKeyValueStore implements KeyValueStore {
  const PreferencesKeyValueStore();

  @override
  Future<String?> read(String key) => SharedPreferencesAsync().getString(key);

  @override
  Future<void> write(String key, String value) =>
      SharedPreferencesAsync().setString(key, value);

  @override
  Future<void> delete(String key) => SharedPreferencesAsync().remove(key);
}
