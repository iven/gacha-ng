import 'package:gacha/data/services/storage/key_value_store.dart';
import 'package:gacha/logging/app_logger.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class SecureStorageException implements Exception {
  const SecureStorageException();

  @override
  String toString() => 'SecureStorageException';
}

/// Stores the persisted auth session in secure storage under `auth.session`.
class SecureSessionStorage {
  SecureSessionStorage(this._store);

  static const _sessionKey = 'auth.session';

  final KeyValueStore _store;
  final AppLogger _logger = AppLogger('SecureSessionStorage');

  Future<String?> readSession() async {
    try {
      return await _store.read(_sessionKey);
    } catch (_) {
      _logger.warning('Failed to read session from secure storage');
      return null;
    }
  }

  Future<void> persistSession(String encodedSession) async {
    try {
      await _store.write(_sessionKey, encodedSession);
    } catch (_) {
      throw const SecureStorageException();
    }
  }

  Future<void> removeSession() async {
    try {
      await _store.delete(_sessionKey);
    } catch (_) {
      _logger.warning('Failed to remove session from secure storage');
    }
  }
}

/// Stores Supabase PKCE values in secure storage using project key names.
class SecurePkceAsyncStorage implements supabase.GotrueAsyncStorage {
  SecurePkceAsyncStorage(this._store);

  final KeyValueStore _store;
  final AppLogger _logger = AppLogger('SecurePkceAsyncStorage');

  static String _storageKey(String key) {
    final normalized = key
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '.')
        .replaceAll(RegExp(r'^\.+|\.+$'), '');
    return 'auth.$normalized';
  }

  @override
  Future<String?> getItem({required String key}) async {
    try {
      return await _store.read(_storageKey(key));
    } catch (_) {
      _logger.warning('Failed to read PKCE value from secure storage');
      return null;
    }
  }

  @override
  Future<void> setItem({required String key, required String value}) async {
    try {
      await _store.write(_storageKey(key), value);
    } catch (_) {
      throw const SecureStorageException();
    }
  }

  @override
  Future<void> removeItem({required String key}) async {
    try {
      await _store.delete(_storageKey(key));
    } catch (_) {
      _logger.warning('Failed to remove PKCE value from secure storage');
    }
  }
}
