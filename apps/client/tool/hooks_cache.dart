// Primes and saves the local cross-worktree hooks_runner cache.
//
// Only uses `dart:io` so `prime` can run before `flutter pub get`.
import 'dart:io';

import 'hooks_runner_snapshot.dart';

const String _cacheDirName = 'gacha-hooks-cache';
const String _snapshotDirName = 'hooks_runner';
const String _sourceRootFileName = 'worktree-root.txt';

class HooksCacheException implements Exception {
  HooksCacheException(this.message);

  final String message;

  @override
  String toString() => 'HooksCacheException: $message';
}

class HooksCache {
  HooksCache({required this.worktreeRoot, required this.gitCommonDir});

  final Directory worktreeRoot;
  final Directory gitCommonDir;

  Directory get hooksRunner =>
      Directory('${worktreeRoot.path}/.dart_tool/$_snapshotDirName');

  Directory get cacheDir => Directory('${gitCommonDir.path}/$_cacheDirName');

  Directory get cachedSnapshot =>
      Directory('${cacheDir.path}/$_snapshotDirName');

  File get sourceRootFile => File('${cacheDir.path}/$_sourceRootFileName');

  /// Replaces this worktree's hooks_runner with the cached snapshot.
  ///
  /// Returns true when a snapshot was primed and false when the cache is
  /// missing. Invalid cache content throws; the CLI reports it and lets Flutter
  /// build normally.
  bool prime() {
    final target = hooksRunner;
    if (!cacheDir.existsSync() || !cachedSnapshot.existsSync()) {
      return false;
    }
    final sourceRoot = _readSourceRoot();
    final temp = Directory(
      _uniquePath(
        Directory('${worktreeRoot.path}/.dart_tool'),
        '$_snapshotDirName.tmp',
      ),
    );
    try {
      copySnapshot(cachedSnapshot, temp);
      rewriteSnapshotRoots(
        temp,
        sourceRoot: sourceRoot,
        targetRoot: worktreeRoot.path,
      );
      validateSnapshot(temp);
      if (!target.existsSync()) {
        temp.renameSync(target.path);
        return true;
      }
      final backup = Directory(
        _uniquePath(
          Directory('${worktreeRoot.path}/.dart_tool'),
          '$_snapshotDirName.old',
        ),
      );
      target.renameSync(backup.path);
      try {
        temp.renameSync(target.path);
      } on Object {
        backup.renameSync(target.path);
        rethrow;
      }
      _deleteIfExists(backup);
      return true;
    } finally {
      _deleteIfExists(temp);
    }
  }

  /// Replaces the cache with a validated snapshot of this worktree's hooks.
  ///
  /// Failure leaves the existing cache untouched.
  bool save() {
    final source = hooksRunner;
    if (!source.existsSync()) {
      return false;
    }
    gitCommonDir.createSync(recursive: true);
    final temp = Directory(_uniquePath(gitCommonDir, '$_cacheDirName.tmp'));
    final backup = Directory(_uniquePath(gitCommonDir, '$_cacheDirName.old'));
    var movedOldCache = false;
    try {
      copySnapshot(source, Directory('${temp.path}/$_snapshotDirName'));
      validateSnapshot(Directory('${temp.path}/$_snapshotDirName'));
      File('${temp.path}/$_sourceRootFileName')
          .writeAsStringSync('${worktreeRoot.path}\n', flush: true);
      if (cacheDir.existsSync()) {
        cacheDir.renameSync(backup.path);
        movedOldCache = true;
      }
      try {
        temp.renameSync(cacheDir.path);
      } on Object {
        if (movedOldCache) {
          backup.renameSync(cacheDir.path);
          movedOldCache = false;
        }
        rethrow;
      }
      if (movedOldCache) {
        _deleteIfExists(backup);
      }
      return true;
    } finally {
      _deleteIfExists(temp);
    }
  }

  String _readSourceRoot() {
    if (!sourceRootFile.existsSync()) {
      throw HooksCacheException('${sourceRootFile.path} does not exist');
    }
    final root = sourceRootFile.readAsStringSync().trim();
    if (root.isEmpty) {
      throw HooksCacheException('${sourceRootFile.path} is empty');
    }
    return root;
  }
}

void _deleteIfExists(Directory directory) {
  if (!directory.existsSync()) {
    return;
  }
  try {
    directory.deleteSync(recursive: true);
  } on FileSystemException {
    // Leave cleanup failures for the next run.
  }
}

String _uniquePath(Directory parent, String prefix) =>
    '${parent.path}/$prefix-$pid-${DateTime.now().microsecondsSinceEpoch}';

int runCli(List<String> args) {
  final cwd = Directory.current;
  if (args.length != 1 || (args.first != 'prime' && args.first != 'save')) {
    stderr.writeln('Usage: hooks_cache.dart <prime|save>');
    return 64;
  }
  final Directory root;
  final Directory commonDir;
  try {
    root = _gitPath(cwd, '--show-toplevel');
    commonDir = _gitPath(cwd, '--git-common-dir');
  } on Object catch (error) {
    stderr.writeln('hooks_cache: $error');
    return 0;
  }
  final cache = HooksCache(worktreeRoot: root, gitCommonDir: commonDir);
  try {
    if (args.first == 'prime') {
      cache.prime();
    } else {
      cache.save();
    }
  } on Object catch (error) {
    stderr.writeln('hooks_cache: $error');
  }
  return 0;
}

Directory _gitPath(Directory cwd, String flag) {
  final result = Process.runSync('git', [
    'rev-parse',
    flag,
  ], workingDirectory: cwd.path);
  final output = result.stdout as String;
  if (result.exitCode != 0) {
    final detail = (result.stderr as String).trim();
    throw HooksCacheException('git rev-parse $flag failed: $detail');
  }
  final value = output.trim();
  if (value.isEmpty) {
    throw HooksCacheException('git rev-parse $flag returned no path');
  }
  if (value.startsWith('/')) {
    return Directory(value);
  }
  return Directory('${cwd.path}/$value');
}

void main(List<String> args) {
  exitCode = runCli(args);
}
