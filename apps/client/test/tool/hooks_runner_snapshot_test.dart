import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/hooks_runner_snapshot.dart';

void main() {
  late Directory temp;
  late Directory snapshot;
  late Directory sourceRoot;
  late Directory targetRoot;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('hooks_snapshot_test');
    addTearDown(() => temp.deleteSync(recursive: true));
    snapshot = Directory('${temp.path}/snapshot');
    sourceRoot = Directory('${temp.path}/worktree-a');
    targetRoot = Directory('${temp.path}/worktree-b');
  });

  group('copySnapshot', () {
    test('copies files and preserves modification times', () {
      final source = Directory('${temp.path}/source');
      final build = Directory('${source.path}/cnativeapi/hash');
      build.createSync(recursive: true);
      final text = File('${build.path}/input.json')
        ..writeAsStringSync('{"root":"${sourceRoot.path}"}');
      final modified = DateTime(2020, 1, 2, 3, 4, 5);
      text.setLastModifiedSync(modified);
      final binary = File('${build.path}/hook.dill')
        ..writeAsBytesSync([0, 1, 2, 3]);
      binary.setLastModifiedSync(modified);

      final destination = Directory('${temp.path}/destination');
      copySnapshot(source, destination);

      expect(
        File('${destination.path}/cnativeapi/hash/input.json')
            .readAsStringSync(),
        '{"root":"${sourceRoot.path}"}',
      );
      expect(
        File('${destination.path}/cnativeapi/hash/hook.dill').readAsBytesSync(),
        [0, 1, 2, 3],
      );
      expect(
        File('${destination.path}/cnativeapi/hash/input.json')
            .lastModifiedSync()
            .millisecondsSinceEpoch,
        modified.millisecondsSinceEpoch,
      );
      expect(
        File('${destination.path}/cnativeapi/hash/hook.dill')
            .lastModifiedSync()
            .millisecondsSinceEpoch,
        modified.millisecondsSinceEpoch,
      );
    });

    test('skips symbolic links', () {
      final source = Directory('${temp.path}/source')..createSync();
      File('${temp.path}/outside.txt').writeAsStringSync('outside');
      Link('${source.path}/link').createSync('${temp.path}/outside.txt');

      final destination = Directory('${temp.path}/destination');
      copySnapshot(source, destination);

      expect(Link('${destination.path}/link').existsSync(), isFalse);
    });
  });

  group('rewriteSnapshotRoots', () {
    test('rewrites text files, skips binaries and symlinks, keeps mtime', () {
      final build = Directory('${snapshot.path}/cnativeapi/hash')
        ..createSync(recursive: true);
      final text = File('${build.path}/input.json')
        ..writeAsStringSync('{"out_dir_shared":"${sourceRoot.path}/shared/"}');
      final binary = File('${build.path}/hook.dill')
        ..writeAsBytesSync([...utf8.encode(sourceRoot.path), 0, 1]);
      final outside = File('${temp.path}/outside.txt')
        ..writeAsStringSync(sourceRoot.path);
      Link('${build.path}/link.txt').createSync(outside.path);
      final modified = DateTime(2020, 1, 2, 3, 4, 5);
      text.setLastModifiedSync(modified);

      rewriteSnapshotRoots(
        snapshot,
        sourceRoot: '${sourceRoot.path}/',
        targetRoot: targetRoot.path,
      );

      expect(
        text.readAsStringSync(),
        '{"out_dir_shared":"${targetRoot.path}/shared/"}',
      );
      expect(binary.readAsBytesSync(), [...utf8.encode(sourceRoot.path), 0, 1]);
      expect(outside.readAsStringSync(), sourceRoot.path);
      expect(
        text.lastModifiedSync().millisecondsSinceEpoch,
        modified.millisecondsSinceEpoch,
      );
    });
  });

  group('validateSnapshot', () {
    void writeValidSnapshot() {
      final build = Directory('${snapshot.path}/cnativeapi/hash')
        ..createSync(recursive: true);
      final shared = Directory('${snapshot.path}/shared/cnativeapi/build/hash')
        ..createSync(recursive: true);
      File('${shared.path}/libcnativeapi.so').writeAsBytesSync([1, 2, 3]);
      File('${build.path}/input.json').writeAsStringSync('{}');
      File('${build.path}/output.json').writeAsStringSync(
        jsonEncode({
          'status': 'success',
          'assets': [
            {
              'type': 'code_assets/code',
              'encoding': {
                'file':
                    '${targetRoot.path}/.dart_tool/hooks_runner/shared/cnativeapi/build/hash/libcnativeapi.so',
              },
            },
          ],
        }),
      );
    }

    test('accepts valid metadata and outputs', () {
      writeValidSnapshot();

      validateSnapshot(snapshot);
    });

    test('rejects invalid JSON metadata', () {
      writeValidSnapshot();
      File('${snapshot.path}/cnativeapi/hash/input.json')
          .writeAsStringSync('{invalid');

      expect(
        () => validateSnapshot(snapshot),
        throwsA(isA<HooksRunnerSnapshotException>()),
      );
    });

    test('rejects a missing recorded output file', () {
      writeValidSnapshot();
      File('${snapshot.path}/shared/cnativeapi/build/hash/libcnativeapi.so')
          .deleteSync();

      expect(
        () => validateSnapshot(snapshot),
        throwsA(isA<HooksRunnerSnapshotException>()),
      );
    });

    test('rejects a build without output.json', () {
      writeValidSnapshot();
      File('${snapshot.path}/cnativeapi/hash/output.json').deleteSync();

      expect(
        () => validateSnapshot(snapshot),
        throwsA(isA<HooksRunnerSnapshotException>()),
      );
    });

    test('rejects a failed output status', () {
      writeValidSnapshot();
      File('${snapshot.path}/cnativeapi/hash/output.json')
          .writeAsStringSync(jsonEncode({'status': 'failure'}));

      expect(
        () => validateSnapshot(snapshot),
        throwsA(isA<HooksRunnerSnapshotException>()),
      );
    });
  });
}
