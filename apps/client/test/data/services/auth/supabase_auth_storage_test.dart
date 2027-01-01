import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/data/services/auth/supabase_auth_storage.dart';
import 'package:gacha/data/services/storage/key_value_store.dart';
import 'package:logging/logging.dart';

void main() {
  group('SecureSessionStorage', () {
    late _MemoryStore store;
    late SecureSessionStorage storage;

    setUp(() {
      store = _MemoryStore();
      storage = SecureSessionStorage(store);
    });

    test('persists, reads and removes auth.session', () async {
      expect(await storage.readSession(), isNull);

      await storage.persistSession('{"access_token":"token"}');
      expect(await storage.readSession(), '{"access_token":"token"}');
      expect(store.values['auth.session'], '{"access_token":"token"}');

      await storage.removeSession();
      expect(await storage.readSession(), isNull);
      expect(store.values.containsKey('auth.session'), isFalse);
    });

    test('reads a failed read as null and logs a fixed warning', () async {
      store.readError = StateError('secret-storage-detail');
      final warnings = await _captureWarnings(() => storage.readSession());

      final result = warnings.result;
      expect(result, isNull);
      expect(
        warnings.records.map((record) => record.message),
        contains('Failed to read session from secure storage'),
      );
      expect(
        warnings.records.map((record) => record.message).join(' '),
        isNot(contains('secret-storage-detail')),
      );
    });

    test('throws SecureStorageException when a write fails', () async {
      store.writeError = StateError('secret-write-detail');

      await expectLater(
        storage.persistSession('secret-session-value'),
        throwsA(isA<SecureStorageException>()),
      );
      expect(store.values, isEmpty);
    });

    test('logs a warning and completes when a delete fails', () async {
      store.deleteError = StateError('secret-delete-detail');
      final warnings = await _captureWarnings(() => storage.removeSession());

      expect(
        warnings.records.map((record) => record.message),
        contains('Failed to remove session from secure storage'),
      );
      expect(
        warnings.records.map((record) => record.message).join(' '),
        isNot(contains('secret-delete-detail')),
      );
    });
  });

  group('SecurePkceAsyncStorage', () {
    late _MemoryStore store;
    late SecurePkceAsyncStorage storage;

    setUp(() {
      store = _MemoryStore();
      storage = SecurePkceAsyncStorage(store);
    });

    test('maps SDK keys to valid project storage keys', () async {
      await storage.setItem(
        key: 'supabase.auth.token-code-verifier',
        value: 'verifier-value',
      );

      expect(
        store.values.keys,
        contains('auth.supabase.auth.token.code.verifier'),
      );
      expect(
        store.values['auth.supabase.auth.token.code.verifier'],
        'verifier-value',
      );
      expect(
        await storage.getItem(key: 'supabase.auth.token-code-verifier'),
        'verifier-value',
      );
      for (final key in store.values.keys) {
        expect(RegExp(r'^[a-z0-9]+(\.[a-z0-9]+)*$').hasMatch(key), isTrue);
      }
    });

    test('round-trips values and keeps different keys separate', () async {
      await storage.setItem(key: 'first-key', value: 'first');
      await storage.setItem(key: 'second-key', value: 'second');

      expect(await storage.getItem(key: 'first-key'), 'first');
      expect(await storage.getItem(key: 'second-key'), 'second');

      await storage.removeItem(key: 'first-key');

      expect(await storage.getItem(key: 'first-key'), isNull);
      expect(await storage.getItem(key: 'second-key'), 'second');
    });

    test('reads a failed get as null and logs a fixed warning', () async {
      store.readError = StateError('secret-read-detail');
      final warnings = await _captureWarnings(
        () => storage.getItem(key: 'pkce-key'),
      );

      expect(warnings.result, isNull);
      expect(
        warnings.records.map((record) => record.message),
        contains('Failed to read PKCE value from secure storage'),
      );
      expect(
        warnings.records.map((record) => record.message).join(' '),
        isNot(contains('secret-read-detail')),
      );
    });

    test('throws SecureStorageException when a write fails', () async {
      store.writeError = StateError('secret-write-detail');

      await expectLater(
        storage.setItem(key: 'pkce-key', value: 'secret-verifier'),
        throwsA(isA<SecureStorageException>()),
      );
      expect(store.values, isEmpty);
    });

    test('logs a warning and completes when removeItem fails', () async {
      store.deleteError = StateError('secret-delete-detail');
      final warnings = await _captureWarnings(
        () => storage.removeItem(key: 'pkce-key'),
      );

      expect(
        warnings.records.map((record) => record.message),
        contains('Failed to remove PKCE value from secure storage'),
      );
      expect(
        warnings.records.map((record) => record.message).join(' '),
        isNot(contains('secret-delete-detail')),
      );
    });
  });
}

Future<({T result, List<LogRecord> records})> _captureWarnings<T>(
  Future<T> Function() action,
) async {
  final originalLevel = Logger.root.level;
  final records = <LogRecord>[];
  Logger.root.level = Level.ALL;
  final subscription = Logger.root.onRecord.listen(records.add);
  try {
    final result = await action();
    await Future<void>.delayed(Duration.zero);
    return (result: result, records: records);
  } finally {
    await subscription.cancel();
    Logger.root.level = originalLevel;
  }
}

class _MemoryStore implements KeyValueStore {
  final Map<String, String> values = {};
  Object? readError;
  Object? writeError;
  Object? deleteError;

  @override
  Future<String?> read(String key) async {
    final error = readError;
    if (error != null) throw error;
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    final error = writeError;
    if (error != null) throw error;
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    final error = deleteError;
    if (error != null) throw error;
    values.remove(key);
  }
}
