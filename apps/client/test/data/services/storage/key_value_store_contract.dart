import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/data/services/storage/key_value_store.dart';

void testKeyValueStoreContract({
  required KeyValueStore Function() createStore,
}) {
  group('KeyValueStore contract', () {
    late KeyValueStore store;

    setUp(() {
      store = createStore();
    });

    test('reads a missing key as null', () async {
      expect(await store.read('missing'), isNull);
    });

    test('reads a written value', () async {
      await store.write('key', 'value');

      expect(await store.read('key'), 'value');
    });

    test('overwrites an existing value', () async {
      await store.write('key', 'first');
      await store.write('key', 'second');

      expect(await store.read('key'), 'second');
    });

    test('deletes a value', () async {
      await store.write('key', 'value');

      await store.delete('key');

      expect(await store.read('key'), isNull);
    });

    test('deleting a missing key is a no-op', () async {
      await store.delete('missing');

      expect(await store.read('missing'), isNull);
    });

    test('stores an empty string as a value', () async {
      await store.write('empty', '');

      expect(await store.read('empty'), '');
      expect(await store.read('missing'), isNull);
    });
  });
}
