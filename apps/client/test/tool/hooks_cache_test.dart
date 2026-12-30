import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/hooks_cache.dart';
import '../../tool/hooks_runner_snapshot.dart';

void main() {
  late Directory temp;
  late Directory gitCommonDir;
  late Directory worktreeA;
  late Directory worktreeB;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('hooks_cache_test');
    addTearDown(() => temp.deleteSync(recursive: true));
    gitCommonDir = Directory('${temp.path}/.git')..createSync();
    worktreeA = Directory('${temp.path}/worktree-a');
    worktreeB = Directory('${temp.path}/worktree-b');
  });

  String buildOutputPath(Directory root) =>
      '${root.path}/.dart_tool/hooks_runner/shared/cnativeapi/build/hash/libcnativeapi.so';

  void writeHooksRunner(Directory root) {
    final hooksRunner = Directory('${root.path}/.dart_tool/hooks_runner');
    final build = Directory('${hooksRunner.path}/cnativeapi/hash')
      ..createSync(recursive: true);
    final shared = Directory('${hooksRunner.path}/shared/cnativeapi/build/hash')
      ..createSync(recursive: true);
    File('${shared.path}/libcnativeapi.so').writeAsBytesSync([1, 2, 3]);
    File('${build.path}/input.json').writeAsStringSync(
      jsonEncode({
        'out_dir_shared': '${hooksRunner.path}/shared/cnativeapi/build/',
        'out_file': '${build.path}/output.json',
      }),
    );
    File('${build.path}/output.json').writeAsStringSync(
      jsonEncode({
        'status': 'success',
        'assets': [
          {
            'type': 'code_assets/code',
            'encoding': {'file': buildOutputPath(root)},
          },
        ],
      }),
    );
    final dill = File('${build.path}/hook.dill')..writeAsBytesSync([0, 1, 2]);
    dill.setLastModifiedSync(DateTime(2020, 1, 2, 3, 4, 5));
  }

  HooksCache cacheFor(Directory worktree) =>
      HooksCache(worktreeRoot: worktree, gitCommonDir: gitCommonDir);

  HooksCache validCache() {
    writeHooksRunner(worktreeA);
    final cache = cacheFor(worktreeA);
    expect(cache.save(), isTrue);
    return cache;
  }

  group('save and prime', () {
    test('saves a snapshot and primes another worktree with rewritten paths', () {
      final cacheA = validCache();

      expect(
        File('${cacheA.cacheDir.path}/worktree-root.txt').readAsStringSync(),
        '${worktreeA.path}\n',
      );
      expect(cacheA.cachedSnapshot.existsSync(), isTrue);

      final cacheB = cacheFor(worktreeB);
      expect(cacheB.prime(), isTrue);
      expect(cacheB.prime(), isTrue);

      final input = File(
        '${worktreeB.path}/.dart_tool/hooks_runner/cnativeapi/hash/input.json',
      ).readAsStringSync();
      expect(input, contains('${worktreeB.path}/.dart_tool/hooks_runner/'));
      expect(input, isNot(contains(worktreeA.path)));
      expect(
        File(
          '${worktreeB.path}/.dart_tool/hooks_runner/shared/cnativeapi/build/hash/libcnativeapi.so',
        ).readAsBytesSync(),
        [1, 2, 3],
      );
      expect(
        File(
          '${worktreeB.path}/.dart_tool/hooks_runner/cnativeapi/hash/hook.dill',
        ).lastModifiedSync().millisecondsSinceEpoch,
        DateTime(2020, 1, 2, 3, 4, 5).millisecondsSinceEpoch,
      );
    });

    test('prime replaces an existing hooks_runner with the cached snapshot', () {
      validCache();
      final stale = Directory('${worktreeB.path}/.dart_tool/hooks_runner/stale')
        ..createSync(recursive: true);
      File('${stale.path}/old.txt').writeAsStringSync('old');
      File(
          '${worktreeB.path}/.dart_tool/hooks_runner/cnativeapi/hash/input.json',
        )
        ..createSync(recursive: true)
        ..writeAsStringSync('stale');
      final cacheB = cacheFor(worktreeB);

      expect(cacheB.prime(), isTrue);

      expect(
        Directory('${worktreeB.path}/.dart_tool/hooks_runner/stale')
            .existsSync(),
        isFalse,
      );
      final input = File(
        '${worktreeB.path}/.dart_tool/hooks_runner/cnativeapi/hash/input.json',
      ).readAsStringSync();
      expect(input, contains('${worktreeB.path}/.dart_tool/hooks_runner/'));
      expect(input, isNot(contains(worktreeA.path)));
      expect(
        File(
          '${worktreeB.path}/.dart_tool/hooks_runner/shared/cnativeapi/build/hash/libcnativeapi.so',
        ).readAsBytesSync(),
        [1, 2, 3],
      );
      expect(
        Directory('${worktreeB.path}/.dart_tool')
            .listSync()
            .where((entity) => entity.path.contains('hooks_runner.old')),
        isEmpty,
      );
    });

    test('prime skips when the cache does not exist', () {
      final cacheB = cacheFor(worktreeB);

      expect(cacheB.prime(), isFalse);
      expect(cacheB.hooksRunner.existsSync(), isFalse);
    });

    test('prime rejects a corrupted cache and cleans the temp directory', () {
      final cacheA = validCache();
      File('${cacheA.cachedSnapshot.path}/cnativeapi/hash/input.json')
          .writeAsStringSync('{broken');
      final cacheB = cacheFor(worktreeB);

      expect(cacheB.prime, throwsA(isA<HooksRunnerSnapshotException>()));
      expect(cacheB.hooksRunner.existsSync(), isFalse);
      final dartTool = Directory('${worktreeB.path}/.dart_tool');
      expect(
        dartTool.existsSync()
            ? dartTool.listSync().where((entity) {
                return entity.path.contains('hooks_runner.tmp');
              })
            : const <FileSystemEntity>[],
        isEmpty,
      );
    });

    test('prime rejects a cache without a source root', () {
      final cacheA = validCache();
      File('${cacheA.cacheDir.path}/worktree-root.txt').deleteSync();
      final cacheB = cacheFor(worktreeB);

      expect(cacheB.prime, throwsA(isA<HooksCacheException>()));
      expect(cacheB.hooksRunner.existsSync(), isFalse);
    });

    test('save skips when the worktree has no hooks_runner', () {
      final cache = cacheFor(worktreeA);

      expect(cache.save(), isFalse);
      expect(cache.cacheDir.existsSync(), isFalse);
    });

    test('save keeps the old cache when the current snapshot is invalid', () {
      final cacheA = validCache();
      final cachedInput = File(
        '${cacheA.cachedSnapshot.path}/cnativeapi/hash/input.json',
      );
      final oldContent = cachedInput.readAsStringSync();
      File('${cacheA.hooksRunner.path}/cnativeapi/hash/output.json')
          .deleteSync();

      expect(cacheA.save, throwsA(isA<HooksRunnerSnapshotException>()));
      expect(cachedInput.readAsStringSync(), oldContent);
      expect(
        File('${cacheA.cacheDir.path}/worktree-root.txt').readAsStringSync(),
        '${worktreeA.path}\n',
      );
      expect(
        gitCommonDir.listSync().where((entity) {
          return entity.path.contains('gacha-hooks-cache.tmp');
        }),
        isEmpty,
      );
    });

    test('save cleans up when the cache destination cannot be replaced', () {
      writeHooksRunner(worktreeA);
      final blocker = File('${gitCommonDir.path}/gacha-hooks-cache')
        ..writeAsStringSync('occupied');
      final cache = cacheFor(worktreeA);

      expect(cache.save, throwsA(isA<FileSystemException>()));
      expect(blocker.readAsStringSync(), 'occupied');
      expect(
        gitCommonDir.listSync().where((entity) {
          return entity.path.contains('gacha-hooks-cache.tmp');
        }),
        isEmpty,
      );
    });
  });
}
