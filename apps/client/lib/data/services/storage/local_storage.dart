import 'package:gacha/data/services/storage/key_value_store.dart';

class LocalStorage {
  const LocalStorage({required this.secure, required this.preferences});

  /// Platform secure storage for session credentials and other secrets.
  final KeyValueStore secure;

  /// Unencrypted storage for non-sensitive preferences.
  final KeyValueStore preferences;
}
